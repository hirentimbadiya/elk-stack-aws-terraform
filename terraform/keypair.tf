# -----------------------------------------------------------------------------
# TLS key pair (created only when var.key_name is empty)
# -----------------------------------------------------------------------------

resource "tls_private_key" "elk" {
  count     = var.key_name == "" ? 1 : 0
  algorithm = "ED25519"
}

resource "aws_key_pair" "elk" {
  count      = var.key_name == "" ? 1 : 0
  key_name   = "${local.name_prefix}-key"
  public_key = tls_private_key.elk[0].public_key_openssh

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-key" })
}

resource "local_file" "private_key" {
  count           = var.key_name == "" ? 1 : 0
  content         = tls_private_key.elk[0].private_key_openssh
  filename        = "${path.module}/.ssh/${local.name_prefix}-key.pem"
  file_permission = "0400"
}

locals {
  ssh_key_name = var.key_name != "" ? var.key_name : aws_key_pair.elk[0].key_name
}
