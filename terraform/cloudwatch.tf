# -----------------------------------------------------------------------------
# CloudWatch Log Groups for ELK node logs
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "elasticsearch" {
  name              = "/elk/${var.environment}/elasticsearch"
  retention_in_days = 14

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-es-logs" })
}

resource "aws_cloudwatch_log_group" "logstash" {
  name              = "/elk/${var.environment}/logstash"
  retention_in_days = 14

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-ls-logs" })
}

resource "aws_cloudwatch_log_group" "logstash_slowlog" {
  name              = "/elk/${var.environment}/logstash-slowlog"
  retention_in_days = 14

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-ls-slowlog" })
}

resource "aws_cloudwatch_log_group" "kibana" {
  name              = "/elk/${var.environment}/kibana"
  retention_in_days = 14

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-kb-logs" })
}

resource "aws_cloudwatch_log_group" "nginx_access" {
  name              = "/elk/${var.environment}/nginx-access"
  retention_in_days = 14

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-nginx-access" })
}

resource "aws_cloudwatch_log_group" "nginx_error" {
  name              = "/elk/${var.environment}/nginx-error"
  retention_in_days = 14

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-nginx-error" })
}

# --- CloudWatch Alarms ---
resource "aws_cloudwatch_metric_alarm" "es_cpu" {
  alarm_name          = "${local.name_prefix}-es-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "Elasticsearch node CPU > 80% for 15 minutes"

  dimensions = {
    InstanceId = aws_instance.elasticsearch.id
  }

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-es-cpu-alarm" })
}

resource "aws_cloudwatch_metric_alarm" "es_disk" {
  alarm_name          = "${local.name_prefix}-es-low-disk"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "disk_used_percent"
  namespace           = "ELK/Elasticsearch"
  period              = 300
  statistic           = "Average"
  threshold           = 85
  alarm_description   = "Elasticsearch data volume > 85% used"

  dimensions = {
    InstanceId = aws_instance.elasticsearch.id
    path       = "/var/lib/elasticsearch"
  }

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-es-disk-alarm" })
}

resource "aws_cloudwatch_metric_alarm" "logstash_cpu" {
  alarm_name          = "${local.name_prefix}-ls-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "Logstash node CPU > 80% for 15 minutes"

  dimensions = {
    InstanceId = aws_instance.logstash.id
  }

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-ls-cpu-alarm" })
}

resource "aws_cloudwatch_metric_alarm" "kibana_cpu" {
  alarm_name          = "${local.name_prefix}-kb-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "Kibana node CPU > 80% for 15 minutes"

  dimensions = {
    InstanceId = aws_instance.kibana.id
  }

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-kb-cpu-alarm" })
}
