# -----------------------------------------------------------------------------
# Security Groups
# -----------------------------------------------------------------------------

# --- Elasticsearch ---
resource "aws_security_group" "elasticsearch" {
  name_prefix = "${local.name_prefix}-es-"
  description = "Elasticsearch node traffic"
  vpc_id      = aws_vpc.main.id

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-es-sg" })

  lifecycle { create_before_destroy = true }
}

resource "aws_security_group_rule" "es_ingress_logstash" {
  type                     = "ingress"
  from_port                = 9200
  to_port                  = 9200
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.logstash.id
  security_group_id        = aws_security_group.elasticsearch.id
  description              = "Logstash to ES HTTP API"
}

resource "aws_security_group_rule" "es_ingress_kibana" {
  type                     = "ingress"
  from_port                = 9200
  to_port                  = 9200
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.kibana.id
  security_group_id        = aws_security_group.elasticsearch.id
  description              = "Kibana to ES HTTP API"
}

resource "aws_security_group_rule" "es_ingress_ssh" {
  type              = "ingress"
  from_port         = 22
  to_port           = 22
  protocol          = "tcp"
  cidr_blocks       = var.allowed_ssh_cidrs
  security_group_id = aws_security_group.elasticsearch.id
  description       = "SSH access"
}

resource "aws_security_group_rule" "es_egress" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.elasticsearch.id
  description       = "All outbound"
}

# --- Logstash ---
resource "aws_security_group" "logstash" {
  name_prefix = "${local.name_prefix}-ls-"
  description = "Logstash node traffic"
  vpc_id      = aws_vpc.main.id

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-ls-sg" })

  lifecycle { create_before_destroy = true }
}

resource "aws_security_group_rule" "ls_ingress_beats" {
  type              = "ingress"
  from_port         = 5044
  to_port           = 5044
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr]
  security_group_id = aws_security_group.logstash.id
  description       = "Beats input from VPC"
}

resource "aws_security_group_rule" "ls_ingress_syslog" {
  type              = "ingress"
  from_port         = 5514
  to_port           = 5514
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr]
  security_group_id = aws_security_group.logstash.id
  description       = "Syslog TCP input from VPC"
}

resource "aws_security_group_rule" "ls_ingress_http" {
  type              = "ingress"
  from_port         = 8080
  to_port           = 8080
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr]
  security_group_id = aws_security_group.logstash.id
  description       = "HTTP JSON input from VPC"
}

resource "aws_security_group_rule" "ls_ingress_ssh" {
  type              = "ingress"
  from_port         = 22
  to_port           = 22
  protocol          = "tcp"
  cidr_blocks       = var.allowed_ssh_cidrs
  security_group_id = aws_security_group.logstash.id
  description       = "SSH access"
}

resource "aws_security_group_rule" "ls_egress" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.logstash.id
  description       = "All outbound"
}

# --- Kibana + Nginx ---
resource "aws_security_group" "kibana" {
  name_prefix = "${local.name_prefix}-kb-"
  description = "Kibana + Nginx reverse proxy traffic"
  vpc_id      = aws_vpc.main.id

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-kb-sg" })

  lifecycle { create_before_destroy = true }
}

resource "aws_security_group_rule" "kb_ingress_https" {
  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = var.allowed_kibana_cidrs
  security_group_id = aws_security_group.kibana.id
  description       = "HTTPS to Nginx/Kibana"
}

resource "aws_security_group_rule" "kb_ingress_http" {
  type              = "ingress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = var.allowed_kibana_cidrs
  security_group_id = aws_security_group.kibana.id
  description       = "HTTP redirect to HTTPS"
}

resource "aws_security_group_rule" "kb_ingress_ssh" {
  type              = "ingress"
  from_port         = 22
  to_port           = 22
  protocol          = "tcp"
  cidr_blocks       = var.allowed_ssh_cidrs
  security_group_id = aws_security_group.kibana.id
  description       = "SSH access"
}

resource "aws_security_group_rule" "kb_egress" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.kibana.id
  description       = "All outbound"
}
