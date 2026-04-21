#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Logstash node bootstrap — installs Logstash with multi-pipeline config,
# dead letter queue, and CloudWatch agent.
# -----------------------------------------------------------------------------
set -euo pipefail
exec > >(tee /var/log/elk-userdata.log) 2>&1

ELK_VERSION="${elk_version}"
LS_HEAP="${ls_heap_size}"
ENVIRONMENT="${environment}"
ES_HOST="${es_private_ip}"

echo "=== [$(date)] Starting Logstash $ELK_VERSION setup ==="

# ---- Install Logstash ----
apt-get update -y
apt-get install -y apt-transport-https curl jq

curl -fsSL https://artifacts.elastic.co/GPG-KEY-elasticsearch | gpg --dearmor -o /usr/share/keyrings/elastic.gpg
echo "deb [signed-by=/usr/share/keyrings/elastic.gpg] https://artifacts.elastic.co/packages/8.x/apt stable main" \
  > /etc/apt/sources.list.d/elastic-8.x.list

apt-get update -y
apt-get install -y "logstash=1:$ELK_VERSION-1"

# ---- JVM heap ----
cat <<EOF > /etc/logstash/jvm.options.d/heap.options
-Xms$LS_HEAP
-Xmx$LS_HEAP
EOF

# ---- Logstash settings ----
cat <<EOF > /etc/logstash/logstash.yml
# Node identity
node.name: logstash-01

# Pipeline settings
pipeline.workers: 2
pipeline.batch.size: 250
pipeline.batch.delay: 50
pipeline.ordered: auto

# Dead letter queue — capture failed events
dead_letter_queue.enable: true
dead_letter_queue.max_bytes: 1024mb

# Monitoring (send metrics to ES)
monitoring.enabled: false

# Logging
log.level: info
path.logs: /var/log/logstash

# Slow log thresholds
slowlog.threshold.warn: 2s
slowlog.threshold.info: 1s
slowlog.threshold.debug: 500ms
EOF

# ---- Multi-pipeline configuration ----
cat <<EOF > /etc/logstash/pipelines.yml
# Pipeline 1: Beats input (Filebeat → Logstash)
- pipeline.id: beats-pipeline
  path.config: "/etc/logstash/conf.d/01-beats.conf"
  pipeline.workers: 2

# Pipeline 2: Syslog input (direct syslog forwarding)
- pipeline.id: syslog-pipeline
  path.config: "/etc/logstash/conf.d/02-syslog.conf"
  pipeline.workers: 1

# Pipeline 3: HTTP JSON input (application webhooks / API logs)
- pipeline.id: http-pipeline
  path.config: "/etc/logstash/conf.d/03-http-json.conf"
  pipeline.workers: 1

# Pipeline 4: Dead letter queue reprocessing
- pipeline.id: dlq-pipeline
  path.config: "/etc/logstash/conf.d/04-dlq.conf"
  pipeline.workers: 1
EOF

# ---- Create pipeline config directory ----
mkdir -p /etc/logstash/conf.d

# ---- Pipeline 1: Beats ----
cat <<'CONF' > /etc/logstash/conf.d/01-beats.conf
input {
  beats {
    port => 5044
    codec => json_lines
    type => "beats"
  }
}

filter {
  # Add received timestamp
  ruby {
    code => 'event.set("received_at", Time.now.utc.iso8601(3))'
  }

  # Parse JSON message body if present
  if [message] =~ /^\{/ {
    json {
      source => "message"
      target => "parsed"
      skip_on_invalid_json => true
    }
  }

  # Enrich with GeoIP for any client_ip field
  if [client_ip] {
    geoip {
      source => "client_ip"
      target => "geo"
    }
  }

  # Extract log level from message
  grok {
    match => { "message" => "(?i)%%{LOGLEVEL:log_level}" }
    tag_on_failure => []
  }

  # Normalize log level to uppercase
  if [log_level] {
    mutate {
      uppercase => ["log_level"]
    }
  }

  # Drop noisy health-check lines
  if [message] =~ /health[-_]?check|readiness|liveness/ {
    drop {}
  }

  mutate {
    remove_field => ["[agent][ephemeral_id]", "[agent][id]", "[agent][version]", "[ecs]"]
  }
}

output {
  if [log_type] == "nginx" {
    elasticsearch {
      hosts => ["http://ES_HOST:9200"]
      index => "nginx-%%{+YYYY.MM.dd}"
      manage_template => false
    }
  } else if [log_type] == "system" {
    elasticsearch {
      hosts => ["http://ES_HOST:9200"]
      index => "syslog-%%{+YYYY.MM.dd}"
      manage_template => false
    }
  } else {
    elasticsearch {
      hosts => ["http://ES_HOST:9200"]
      index => "app-logs-%%{+YYYY.MM.dd}"
      manage_template => false
    }
  }
}
CONF

# ---- Pipeline 2: Syslog ----
cat <<'CONF' > /etc/logstash/conf.d/02-syslog.conf
input {
  syslog {
    port => 5514
    type => "syslog"
    codec => plain
  }
}

filter {
  grok {
    match => {
      "message" => [
        "%%{SYSLOGTIMESTAMP:syslog_timestamp} %%{SYSLOGHOST:syslog_host} %%{DATA:syslog_program}(?:\[%%{POSINT:syslog_pid}\])?: %%{GREEDYDATA:syslog_message}",
        "%%{GREEDYDATA:syslog_message}"
      ]
    }
    tag_on_failure => ["_syslog_parse_failure"]
  }

  date {
    match => ["syslog_timestamp", "MMM  d HH:mm:ss", "MMM dd HH:mm:ss"]
    target => "@timestamp"
  }

  # Map syslog severity
  if [severity] {
    translate {
      field       => "severity"
      destination => "severity_label"
      dictionary  => {
        "0" => "EMERGENCY"
        "1" => "ALERT"
        "2" => "CRITICAL"
        "3" => "ERROR"
        "4" => "WARNING"
        "5" => "NOTICE"
        "6" => "INFO"
        "7" => "DEBUG"
      }
      fallback => "UNKNOWN"
    }
  }

  mutate {
    remove_field => ["message"]
    rename => { "syslog_message" => "message" }
  }
}

output {
  elasticsearch {
    hosts => ["http://ES_HOST:9200"]
    index => "syslog-%%{+YYYY.MM.dd}"
    manage_template => false
  }
}
CONF

# ---- Pipeline 3: HTTP JSON ----
cat <<'CONF' > /etc/logstash/conf.d/03-http-json.conf
input {
  http {
    port => 8080
    codec => json
    type => "http-json"
  }
}

filter {
  # Validate required fields
  if ![service] {
    mutate { add_field => { "service" => "unknown" } }
  }

  # Parse timestamp if provided
  if [timestamp] {
    date {
      match => ["timestamp", "ISO8601", "yyyy-MM-dd HH:mm:ss"]
      target => "@timestamp"
      remove_field => ["timestamp"]
    }
  }

  # Fingerprint for deduplication
  fingerprint {
    source => ["message", "service", "@timestamp"]
    target => "[@metadata][fingerprint]"
    method => "SHA256"
    concatenate_sources => true
  }

  mutate {
    remove_field => ["headers", "[host][headers]"]
  }
}

output {
  elasticsearch {
    hosts => ["http://ES_HOST:9200"]
    index => "app-logs-%%{[service]}-%%{+YYYY.MM.dd}"
    document_id => "%%{[@metadata][fingerprint]}"
    manage_template => false
  }
}
CONF

# ---- Pipeline 4: Dead Letter Queue reprocessor ----
cat <<'CONF' > /etc/logstash/conf.d/04-dlq.conf
input {
  dead_letter_queue {
    path => "/var/lib/logstash/dead_letter_queue"
    commit_offsets => true
    pipeline_id => "beats-pipeline"
  }
}

filter {
  mutate {
    add_field => { "reprocessed" => "true" }
    add_tag   => ["dlq"]
  }
}

output {
  elasticsearch {
    hosts => ["http://ES_HOST:9200"]
    index => "dlq-reprocessed-%%{+YYYY.MM.dd}"
    manage_template => false
  }
}
CONF

# ---- Replace ES_HOST placeholder in all pipeline configs ----
sed -i "s/ES_HOST/$ES_HOST/g" /etc/logstash/conf.d/*.conf

# ---- Permissions ----
chown -R logstash:logstash /etc/logstash
chown -R logstash:logstash /var/log/logstash

# ---- Start Logstash ----
systemctl daemon-reload
systemctl enable logstash
systemctl start logstash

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
            "file_path": "/var/log/logstash/logstash-plain.log",
            "log_group_name": "/elk/$ENVIRONMENT/logstash",
            "log_stream_name": "{instance_id}",
            "retention_in_days": 14
          },
          {
            "file_path": "/var/log/logstash/logstash-slowlog-plain.log",
            "log_group_name": "/elk/$ENVIRONMENT/logstash-slowlog",
            "log_stream_name": "{instance_id}",
            "retention_in_days": 14
          }
        ]
      }
    }
  },
  "metrics": {
    "namespace": "ELK/Logstash",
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

echo "=== [$(date)] Logstash setup complete ==="
