#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Elasticsearch node bootstrap — installs ES, configures cluster, sets up
# ILM policies, S3 snapshot repository, and automated snapshot cron.
# -----------------------------------------------------------------------------
set -euo pipefail
exec > >(tee /var/log/elk-userdata.log) 2>&1

ELK_VERSION="${elk_version}"
ES_HEAP="${es_heap_size}"
NODE_NAME="${node_name}"
CLUSTER_NAME="${cluster_name}"
S3_BUCKET="${s3_bucket}"
AWS_REGION="${aws_region}"
ENVIRONMENT="${environment}"
RETENTION_DAYS="${retention_days}"
SNAPSHOT_SCHEDULE="${snapshot_schedule}"

echo "=== [$(date)] Starting Elasticsearch $ELK_VERSION setup ==="

# ---- System tuning ----
sysctl -w vm.max_map_count=262144
echo "vm.max_map_count=262144" >> /etc/sysctl.d/99-elasticsearch.conf
sysctl -w vm.swappiness=1
echo "vm.swappiness=1" >> /etc/sysctl.d/99-elasticsearch.conf
sysctl --system

# Disable swap
swapoff -a
sed -i '/swap/d' /etc/fstab

# Increase file descriptors
cat <<EOF > /etc/security/limits.d/99-elasticsearch.conf
elasticsearch soft nofile 65535
elasticsearch hard nofile 65535
elasticsearch soft memlock unlimited
elasticsearch hard memlock unlimited
EOF

# ---- Mount data volume ----
DATA_DEVICE="/dev/nvme1n1"
mkdir -p /var/lib/elasticsearch

# Wait for device
for i in $(seq 1 30); do
  [ -b "$DATA_DEVICE" ] && break
  echo "Waiting for $DATA_DEVICE..."
  sleep 2
done

if [ -b "$DATA_DEVICE" ]; then
  mkfs.ext4 -F "$DATA_DEVICE"
  mount "$DATA_DEVICE" /var/lib/elasticsearch
  echo "$DATA_DEVICE /var/lib/elasticsearch ext4 defaults,nofail 0 2" >> /etc/fstab
fi

# ---- Install Elasticsearch ----
apt-get update -y
apt-get install -y apt-transport-https curl jq

curl -fsSL https://artifacts.elastic.co/GPG-KEY-elasticsearch | gpg --dearmor -o /usr/share/keyrings/elastic.gpg
echo "deb [signed-by=/usr/share/keyrings/elastic.gpg] https://artifacts.elastic.co/packages/8.x/apt stable main" \
  > /etc/apt/sources.list.d/elastic-8.x.list

apt-get update -y
apt-get install -y "elasticsearch=$ELK_VERSION"

# ---- Install S3 repository plugin ----
/usr/share/elasticsearch/bin/elasticsearch-plugin install --batch repository-s3

# ---- Elasticsearch configuration ----
cat <<EOF > /etc/elasticsearch/elasticsearch.yml
# Cluster
cluster.name: $CLUSTER_NAME
node.name: $NODE_NAME
node.roles: [master, data, ingest]

# Paths
path.data: /var/lib/elasticsearch
path.logs: /var/log/elasticsearch

# Network — bind to all interfaces, allow connections from VPC
network.host: 0.0.0.0
http.port: 9200
transport.port: 9300

# Discovery — single-node mode
discovery.type: single-node

# Security — disabled for simplicity (Nginx handles auth)
xpack.security.enabled: false
xpack.security.enrollment.enabled: false

# Monitoring
xpack.monitoring.collection.enabled: true

# ILM
xpack.ilm.enabled: true

# Snapshot
action.destructive_requires_name: true
EOF

# ---- JVM heap ----
cat <<EOF > /etc/elasticsearch/jvm.options.d/heap.options
-Xms$ES_HEAP
-Xmx$ES_HEAP
EOF

# ---- Permissions ----
chown -R elasticsearch:elasticsearch /var/lib/elasticsearch
chown -R elasticsearch:elasticsearch /etc/elasticsearch

# ---- Start Elasticsearch ----
systemctl daemon-reload
systemctl enable elasticsearch
systemctl start elasticsearch

# ---- Wait for ES to be ready ----
echo "Waiting for Elasticsearch to start..."
ES_READY="false"
for i in $(seq 1 60); do
  if curl -sf http://localhost:9200/_cluster/health > /dev/null 2>&1; then
    echo "Elasticsearch is ready."
    ES_READY="true"
    break
  fi
  sleep 5
done

if [ "$ES_READY" != "true" ]; then
  echo "Elasticsearch did not become ready in time."
  exit 1
fi

# ---- Create ILM policy ----
curl -sf -X PUT "http://localhost:9200/_ilm/policy/elk-log-lifecycle" \
  -H 'Content-Type: application/json' -d "{
  \"policy\": {
    \"phases\": {
      \"hot\": {
        \"min_age\": \"0ms\",
        \"actions\": {
          \"set_priority\": { \"priority\": 100 }
        }
      },
      \"warm\": {
        \"min_age\": \"2d\",
        \"actions\": {
          \"forcemerge\": { \"max_num_segments\": 1 },
          \"shrink\": { \"number_of_shards\": 1 },
          \"set_priority\": { \"priority\": 50 }
        }
      },
      \"cold\": {
        \"min_age\": \"7d\",
        \"actions\": {
          \"set_priority\": { \"priority\": 0 },
          \"readonly\": {}
        }
      },
      \"delete\": {
        \"min_age\": \"$${RETENTION_DAYS}d\",
        \"actions\": {
          \"delete\": {}
        }
      }
    }
  }
}"

# ---- Create index template with ILM ----
curl -sf -X PUT "http://localhost:9200/_index_template/elk-logs-template" \
  -H 'Content-Type: application/json' -d '{
  "index_patterns": ["app-logs-*", "syslog-*", "nginx-*", "dlq-reprocessed-*"],
  "template": {
    "settings": {
      "number_of_shards": 1,
      "number_of_replicas": 0,
      "index.lifecycle.name": "elk-log-lifecycle"
    }
  },
  "priority": 200
}'

# ---- Register S3 snapshot repository ----
curl -sf -X PUT "http://localhost:9200/_snapshot/s3-backups" \
  -H 'Content-Type: application/json' -d "{
  \"type\": \"s3\",
  \"settings\": {
    \"bucket\": \"$S3_BUCKET\",
    \"region\": \"$AWS_REGION\",
    \"base_path\": \"elasticsearch-snapshots\"
  }
}"

# ---- Create SLM (Snapshot Lifecycle Management) policy ----
curl -sf -X PUT "http://localhost:9200/_slm/policy/nightly-snapshots" \
  -H 'Content-Type: application/json' -d "{
  \"schedule\": \"$SNAPSHOT_SCHEDULE\",
  \"name\": \"<nightly-snap-{now/d}>\",
  \"repository\": \"s3-backups\",
  \"config\": {
    \"indices\": [\"*\"],
    \"ignore_unavailable\": true,
    \"include_global_state\": false
  },
  \"retention\": {
    \"expire_after\": \"30d\",
    \"min_count\": 5,
    \"max_count\": 50
  }
}"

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
            "file_path": "/var/log/elasticsearch/*.log",
            "log_group_name": "/elk/$ENVIRONMENT/elasticsearch",
            "log_stream_name": "{instance_id}",
            "retention_in_days": 14
          }
        ]
      }
    }
  },
  "metrics": {
    "namespace": "ELK/Elasticsearch",
    "metrics_collected": {
      "disk": {
        "measurement": ["used_percent"],
        "resources": ["/var/lib/elasticsearch"]
      },
      "mem": {
        "measurement": ["mem_used_percent"]
      },
      "cpu": {
        "measurement": ["cpu_usage_active"],
        "totalcpu": true
      }
    }
  }
}
EOF

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 \
  -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json -s

echo "=== [$(date)] Elasticsearch setup complete ==="
