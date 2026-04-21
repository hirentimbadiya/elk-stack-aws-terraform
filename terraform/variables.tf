# -----------------------------------------------------------------------------
# Variables for self-hosted ELK Stack on AWS EC2
# -----------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project identifier used in resource naming"
  type        = string
  default     = "elk-stack"
}

variable "environment" {
  description = "Deployment environment (dev, staging, prod)"
  type        = string
  default     = "dev"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.50.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets"
  type        = list(string)
  default     = ["10.50.1.0/24", "10.50.2.0/24"]
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets"
  type        = list(string)
  default     = ["10.50.10.0/24", "10.50.11.0/24"]
}

variable "elasticsearch_instance_type" {
  description = "EC2 instance type for Elasticsearch node"
  type        = string
  default     = "t3.medium"
}

variable "logstash_instance_type" {
  description = "EC2 instance type for Logstash node"
  type        = string
  default     = "t3.medium"
}

variable "kibana_instance_type" {
  description = "EC2 instance type for Kibana + Nginx node"
  type        = string
  default     = "t3.small"
}

variable "elasticsearch_volume_size" {
  description = "EBS volume size in GB for Elasticsearch data"
  type        = number
  default     = 50
}

variable "elk_version" {
  description = "Elastic Stack version to install"
  type        = string
  default     = "8.17.0"
}

variable "key_name" {
  description = "Name of an existing EC2 key pair for SSH access (leave empty to create one)"
  type        = string
  default     = ""
}

variable "private_key_path" {
  description = "Local path to the private key file that matches key_name (used for SSH output commands)"
  type        = string
  default     = ""
}

variable "allowed_ssh_cidrs" {
  description = "CIDR blocks allowed to SSH into instances"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "allowed_kibana_cidrs" {
  description = "CIDR blocks allowed to access Kibana via Nginx"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "snapshot_bucket_name" {
  description = "S3 bucket name for Elasticsearch snapshots (auto-generated if empty)"
  type        = string
  default     = ""
}

variable "snapshot_schedule" {
  description = "Five-field cron expression for automated ES snapshots (UTC)"
  type        = string
  default     = "0 2 * * *"

  validation {
    condition     = can(regex("^\\S+\\s+\\S+\\s+\\S+\\s+\\S+\\s+\\S+$", trimspace(var.snapshot_schedule)))
    error_message = "snapshot_schedule must be a standard five-field cron expression, for example: 0 2 * * *"
  }
}

variable "log_retention_days" {
  description = "Number of days to retain indices before ILM deletes them"
  type        = number
  default     = 30
}

variable "extra_tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
