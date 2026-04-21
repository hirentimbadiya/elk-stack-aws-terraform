#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Kibana + Nginx reverse proxy bootstrap — installs Kibana, configures Nginx
# with self-signed TLS and HTTP basic auth, plus CloudWatch agent.
# -----------------------------------------------------------------------------
set -euo pipefail
exec > >(tee /var/log/elk-userdata.log) 2>&1

ELK_VERSION="${elk_version}"
ENVIRONMENT="${environment}"
ES_HOST="${es_private_ip}"

echo "=== [$(date)] Starting Kibana $ELK_VERSION + Nginx setup ==="

PUBLIC_BASE_URL="https://localhost"
IMDS_TOKEN="$(curl -fsS -X PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" || true)"

if [ -n "$IMDS_TOKEN" ]; then
  PUBLIC_IP="$(curl -fsS -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" \
    "http://169.254.169.254/latest/meta-data/public-ipv4" || true)"
else
  PUBLIC_IP="$(curl -fsS "http://169.254.169.254/latest/meta-data/public-ipv4" || true)"
fi

if [ -n "$PUBLIC_IP" ]; then
  PUBLIC_BASE_URL="https://$PUBLIC_IP"
fi

# ---- Install Kibana ----
apt-get update -y
apt-get install -y apt-transport-https curl jq nginx apache2-utils

curl -fsSL https://artifacts.elastic.co/GPG-KEY-elasticsearch | gpg --dearmor -o /usr/share/keyrings/elastic.gpg
echo "deb [signed-by=/usr/share/keyrings/elastic.gpg] https://artifacts.elastic.co/packages/8.x/apt stable main" \
  > /etc/apt/sources.list.d/elastic-8.x.list

apt-get update -y
apt-get install -y "kibana=$ELK_VERSION"

# ---- Kibana configuration ----
cat <<EOF > /etc/kibana/kibana.yml
# Server
server.port: 5601
server.host: "127.0.0.1"
server.name: "kibana"
server.publicBaseUrl: "$PUBLIC_BASE_URL"

# Elasticsearch connection
elasticsearch.hosts: ["http://$ES_HOST:9200"]
elasticsearch.requestTimeout: 30000
elasticsearch.pingTimeout: 3000

# Logging
logging:
  appenders:
    file:
      type: file
      fileName: /var/log/kibana/kibana.log
      layout:
        type: json
    console:
      type: console
      layout:
        type: pattern
  root:
    appenders: [file, console]
    level: info

# Telemetry
telemetry.enabled: false

# Security (xpack security disabled on ES side)
xpack.security.enabled: false

# Saved objects encryption key (required for alerting, etc.)
xpack.encryptedSavedObjects.encryptionKey: "$(openssl rand -hex 16)"
xpack.reporting.encryptionKey: "$(openssl rand -hex 16)"
xpack.security.encryptionKey: "$(openssl rand -hex 16)"
EOF

# ---- Create Kibana log directory ----
mkdir -p /var/log/kibana
chown -R kibana:kibana /var/log/kibana

# ---- Start Kibana ----
systemctl daemon-reload
systemctl enable kibana
systemctl start kibana

# ---- Generate self-signed TLS certificate ----
mkdir -p /etc/nginx/ssl
openssl req -x509 -nodes -days 365 \
  -newkey rsa:2048 \
  -keyout /etc/nginx/ssl/kibana.key \
  -out /etc/nginx/ssl/kibana.crt \
  -subj "/CN=elk-kibana/O=ELK-Stack/C=US"

# ---- Create HTTP basic auth file ----
# Default credentials: admin / changeme (change after deployment)
htpasswd -bc /etc/nginx/.htpasswd admin changeme

# ---- Nginx reverse proxy configuration ----
cat <<'NGINX' > /etc/nginx/sites-available/kibana
# Redirect HTTP → HTTPS
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    return 301 https://$host$request_uri;
}

# HTTPS reverse proxy to Kibana
server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;

    ssl_certificate     /etc/nginx/ssl/kibana.crt;
    ssl_certificate_key /etc/nginx/ssl/kibana.key;
    ssl_protocols       TLSv1.2 TLSv1.3;
    ssl_ciphers         HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;
    ssl_session_cache   shared:SSL:10m;
    ssl_session_timeout 10m;

    # Security headers
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;

    # Basic auth
    auth_basic "ELK Stack — Restricted Access";
    auth_basic_user_file /etc/nginx/.htpasswd;

    # Proxy to Kibana
    location / {
        proxy_pass http://127.0.0.1:5601;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_buffering off;
        proxy_read_timeout 90s;
    }

    # Health check endpoint (no auth required)
    location /api/status {
        auth_basic off;
        proxy_pass http://127.0.0.1:5601/api/status;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
    }

    # Deny direct access to ES API through Kibana
    location ~ ^/elasticsearch/ {
        deny all;
        return 403;
    }

    access_log /var/log/nginx/kibana-access.log;
    error_log  /var/log/nginx/kibana-error.log;
}
NGINX

# ---- Enable site ----
rm -f /etc/nginx/sites-enabled/default
ln -sf /etc/nginx/sites-available/kibana /etc/nginx/sites-enabled/kibana

nginx -t
systemctl restart nginx
systemctl enable nginx

# ---- Install CloudWatch agent ----
curl -fsSL "https://amazoncloudwatch-agent.s3.amazonaws.com/ubuntu/amd64/latest/amazon-cloudwatch-agent.deb" -o /tmp/cw-agent.deb
dpkg -i /tmp/cw-agent.deb
rm -f /tmp/cw-agent.deb

cat <<EOF > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json
{
  "agent": { "metrics_collection_interval": 60 },
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          {
            "file_path": "/var/log/kibana/kibana.log",
            "log_group_name": "/elk/$ENVIRONMENT/kibana",
            "log_stream_name": "{instance_id}",
            "retention_in_days": 14
          },
          {
            "file_path": "/var/log/nginx/kibana-access.log",
            "log_group_name": "/elk/$ENVIRONMENT/nginx-access",
            "log_stream_name": "{instance_id}",
            "retention_in_days": 14
          },
          {
            "file_path": "/var/log/nginx/kibana-error.log",
            "log_group_name": "/elk/$ENVIRONMENT/nginx-error",
            "log_stream_name": "{instance_id}",
            "retention_in_days": 14
          }
        ]
      }
    }
  },
  "metrics": {
    "namespace": "ELK/Kibana",
    "metrics_collected": {
      "mem": { "measurement": ["mem_used_percent"] },
      "cpu": { "measurement": ["cpu_usage_active"], "totalcpu": true }
    }
  }
}
EOF

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 \
  -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json -s

echo "=== [$(date)] Kibana + Nginx setup complete ==="
echo "Access Kibana at https://<public-ip> (admin / changeme)"
