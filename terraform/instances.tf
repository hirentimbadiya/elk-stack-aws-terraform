# -----------------------------------------------------------------------------
# EC2 Instances — Elasticsearch, Logstash, Kibana
# -----------------------------------------------------------------------------

# --- Elasticsearch node (private subnet) ---
resource "aws_instance" "elasticsearch" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.elasticsearch_instance_type
  subnet_id              = aws_subnet.private[0].id
  vpc_security_group_ids = [aws_security_group.elasticsearch.id]
  iam_instance_profile   = aws_iam_instance_profile.elasticsearch.name
  key_name               = local.ssh_key_name

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    encrypted             = true
    delete_on_termination = true
  }

  ebs_block_device {
    device_name           = "/dev/sdf"
    volume_type           = "gp3"
    volume_size           = var.elasticsearch_volume_size
    encrypted             = true
    delete_on_termination = true
  }

  user_data = templatefile("${path.module}/scripts/elasticsearch-userdata.sh", {
    elk_version       = var.elk_version
    es_heap_size      = "512m"
    node_name         = "${local.name_prefix}-es-01"
    cluster_name      = "${local.name_prefix}-cluster"
    s3_bucket         = aws_s3_bucket.snapshots.id
    aws_region        = var.aws_region
    environment       = var.environment
    retention_days    = var.log_retention_days
    snapshot_schedule = local.snapshot_schedule_quartz
  })

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-elasticsearch" })

  depends_on = [aws_nat_gateway.main]
}

# --- Logstash node (private subnet) ---
resource "aws_instance" "logstash" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.logstash_instance_type
  subnet_id              = aws_subnet.private[0].id
  vpc_security_group_ids = [aws_security_group.logstash.id]
  iam_instance_profile   = aws_iam_instance_profile.logstash.name
  key_name               = local.ssh_key_name

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    encrypted             = true
    delete_on_termination = true
  }

  user_data = templatefile("${path.module}/scripts/logstash-userdata.sh", {
    elk_version   = var.elk_version
    ls_heap_size  = "512m"
    environment   = var.environment
    es_private_ip = aws_instance.elasticsearch.private_ip
  })

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-logstash" })

  depends_on = [aws_instance.elasticsearch]
}

# --- Kibana + Nginx node (public subnet) ---
resource "aws_instance" "kibana" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.kibana_instance_type
  subnet_id              = aws_subnet.public[0].id
  vpc_security_group_ids = [aws_security_group.kibana.id]
  iam_instance_profile   = aws_iam_instance_profile.kibana.name
  key_name               = local.ssh_key_name

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    encrypted             = true
    delete_on_termination = true
  }

  user_data = templatefile("${path.module}/scripts/kibana-userdata.sh", {
    elk_version   = var.elk_version
    environment   = var.environment
    es_private_ip = aws_instance.elasticsearch.private_ip
  })

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-kibana" })

  depends_on = [aws_instance.elasticsearch]
}
