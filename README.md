# ELK Stack on AWS

Self-hosted centralized logging platform on AWS using Terraform, Elasticsearch, Logstash, Kibana, Filebeat, and CloudWatch.

This project provisions a single-environment ELK stack on EC2 with private ingestion and storage tiers, a public Kibana entrypoint behind Nginx, S3-backed snapshots, and opinionated bootstrap automation through instance `user_data`.

## Why This Project

I built this project to demonstrate infrastructure design for a real logging platform rather than a toy application deployment. It covers:

- network isolation with public and private subnets
- automated EC2 bootstrap for all stack components
- centralized log ingestion with multiple Logstash pipelines
- Elasticsearch lifecycle and snapshot management
- operational visibility with CloudWatch logs and alarms

## Architecture

```text
┌─────────────────────────────────────────────────────────────────────┐
│                          VPC (10.50.0.0/16)                        │
│                                                                     │
│  ┌─── Public Subnet ──────────────────────────────────────────┐    │
│  │  ┌──────────────────────┐                                  │    │
│  │  │ Kibana + Nginx       │◄──── HTTPS (443) ◄── Users       │    │
│  │  │ - self-signed TLS    │                                  │    │
│  │  │ - basic auth         │                                  │    │
│  │  │ - security headers   │                                  │    │
│  │  └──────────┬───────────┘                                  │    │
│  └─────────────┼──────────────────────────────────────────────┘    │
│                │                                                     │
│  ┌─── Private Subnet ─────────────────────────────────────────┐    │
│  │  ┌─────────▼────────────┐    ┌──────────────────────┐      │    │
│  │  │ Elasticsearch        │◄───│ Logstash             │      │    │
│  │  │ - EBS-backed data    │    │ - Beats pipeline     │      │    │
│  │  │ - ILM policies       │    │ - Syslog pipeline    │      │    │
│  │  │ - S3 snapshots       │    │ - HTTP JSON pipeline │      │    │
│  │  │ - CloudWatch agent   │    │ - DLQ reprocessor    │      │    │
│  │  └──────────────────────┘    └──────────┬───────────┘      │    │
│  │                                          │ :5044            │    │
│  │                              ┌───────────▼──────────┐       │    │
│  │                              │ Filebeat agents      │       │    │
│  │                              │ on app servers       │       │    │
│  │                              └──────────────────────┘       │    │
│  └─────────────────────────────────────────────────────────────┘    │
│                                                                     │
│  Supporting services: S3 snapshots, IAM instance profiles, NAT,     │
│  CloudWatch log groups, CPU alarms, and ES disk utilization alarm   │
└─────────────────────────────────────────────────────────────────────┘
```

## Request Flow

```text
Application logs -> Filebeat -> Logstash -> Elasticsearch -> Kibana
Browser -> Nginx -> Kibana -> Elasticsearch
```

## What Gets Deployed

- `Elasticsearch` on a private EC2 instance with a dedicated encrypted EBS data volume
- `Logstash` on a private EC2 instance with four ingestion pipelines
- `Kibana` on a public EC2 instance, exposed through Nginx over HTTPS
- `S3` bucket for Elasticsearch snapshots with versioning and encryption
- `CloudWatch` log groups and alarms for basic operational visibility
- `IAM` roles and instance profiles for snapshot and monitoring permissions

## Key Implementation Details

- `Terraform` manages the AWS infrastructure in [`terraform/`](terraform/).
- `user_data` scripts install and configure Elasticsearch, Logstash, Kibana, Nginx, and the CloudWatch agent automatically.
- `Logstash` uses four pipelines:

| Pipeline | Port | Purpose |
|----------|------|---------|
| Beats | `5044` | Filebeat ingestion, JSON parsing, log level extraction, GeoIP enrichment |
| Syslog | `5514` | Direct syslog ingestion and parsing |
| HTTP JSON | `8080` | Structured application events or webhooks |
| DLQ | — | Reprocessing failed events from the dead letter queue |

- `Filebeat` config in [`configs/filebeat/filebeat.yml`](configs/filebeat/filebeat.yml) supports:
  JSON app logs, plain-text app logs, Nginx access/error logs, auth logs, and syslog.
- `ILM` applies hot, warm, cold, and delete phases to time-based indices.
- `SLM` creates automated Elasticsearch snapshots in S3 on a configurable schedule.

## Repository Structure

```text
elk-stack/
├── configs/
│   └── filebeat/
│       └── filebeat.yml
├── terraform/
│   ├── cloudwatch.tf
│   ├── data.tf
│   ├── iam.tf
│   ├── instances.tf
│   ├── keypair.tf
│   ├── locals.tf
│   ├── network.tf
│   ├── outputs.tf
│   ├── s3.tf
│   ├── security_groups.tf
│   ├── terraform.tfvars.example
│   ├── variables.tf
│   ├── versions.tf
│   └── scripts/
│       ├── elasticsearch-userdata.sh
│       ├── kibana-userdata.sh
│       └── logstash-userdata.sh
├── .gitignore
├── LICENSE
└── README.md
```

## Quick Start

Prerequisites:

- Terraform `>= 1.5`
- AWS CLI configured with credentials
- AWS permissions to create VPC, EC2, IAM, CloudWatch, and S3 resources

Deploy:

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars

# Replace the example CIDRs with your own IP or VPN range
# Optionally set key_name and private_key_path if you already have an EC2 key pair

terraform init
terraform plan
terraform apply
```

After deployment:

```bash
terraform output kibana_url
terraform output ssh_command_kibana
terraform output ssh_tunnel_elasticsearch
```

Default Kibana credentials are `admin / changeme`. Change them immediately after first login.

## Filebeat Deployment

Copy [`configs/filebeat/filebeat.yml`](configs/filebeat/filebeat.yml) to any application server that should ship logs to the stack and replace the template placeholders:

```bash
curl -fsSL https://artifacts.elastic.co/GPG-KEY-elasticsearch | sudo gpg --dearmor -o /usr/share/keyrings/elastic.gpg
echo "deb [signed-by=/usr/share/keyrings/elastic.gpg] https://artifacts.elastic.co/packages/8.x/apt stable main" | sudo tee /etc/apt/sources.list.d/elastic-8.x.list
sudo apt-get update
sudo apt-get install -y filebeat

sudo cp filebeat.yml /etc/filebeat/filebeat.yml
# Edit logstash_host, hostname, and environment

sudo systemctl enable filebeat
sudo systemctl start filebeat
```

## Useful Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `aws_region` | `us-east-1` | AWS deployment region |
| `environment` | `dev` | Environment name used in resource naming |
| `elk_version` | `8.17.0` | Elastic Stack version |
| `elasticsearch_instance_type` | `t3.medium` | Elasticsearch instance size |
| `logstash_instance_type` | `t3.medium` | Logstash instance size |
| `kibana_instance_type` | `t3.small` | Kibana instance size |
| `elasticsearch_volume_size` | `50` | Elasticsearch data volume size in GB |
| `log_retention_days` | `30` | Age at which indices are deleted by ILM |
| `snapshot_schedule` | `0 2 * * *` | Five-field cron schedule for snapshots in UTC |

## Validation

```bash
cd terraform
terraform fmt -recursive
terraform validate
```

## Trade-Offs And Next Improvements

This repository is intentionally a strong portfolio project, but it is not pretending to be a multi-region production platform.

- It deploys one instance per role, so it is not highly available.
- Elasticsearch security is disabled internally and access is protected at the Nginx layer instead.
- TLS uses a self-signed certificate for simplicity.
- NAT is single-AZ and cost-optimized rather than fully redundant.

If I were taking it further, I would add:

- an Auto Scaling or container-based ingestion tier
- internal TLS and Elasticsearch authentication
- managed secrets instead of bootstrap-time static credentials
- DNS-backed certificates and a domain for Kibana
- multi-node Elasticsearch for resilience

## Cleanup

```bash
cd terraform
terraform destroy
```

## License

MIT
