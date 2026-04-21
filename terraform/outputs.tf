# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.main.id
}

output "elasticsearch_private_ip" {
  description = "Private IP of the Elasticsearch instance"
  value       = aws_instance.elasticsearch.private_ip
}

output "logstash_private_ip" {
  description = "Private IP of the Logstash instance"
  value       = aws_instance.logstash.private_ip
}

output "kibana_public_ip" {
  description = "Public IP of the Kibana/Nginx instance"
  value       = aws_instance.kibana.public_ip
}

output "kibana_url" {
  description = "URL to access Kibana via Nginx reverse proxy"
  value       = "https://${aws_instance.kibana.public_ip}"
}

output "snapshot_bucket" {
  description = "S3 bucket for Elasticsearch snapshots"
  value       = aws_s3_bucket.snapshots.id
}

output "ssh_key_file" {
  description = "Path to the generated SSH private key (if created)"
  value = var.key_name == "" ? local_file.private_key[0].filename : (
    var.private_key_path != "" ? var.private_key_path : "Using existing EC2 key pair ${var.key_name}; set private_key_path for ready-to-run SSH commands"
  )
}

output "ssh_command_kibana" {
  description = "SSH command to connect to Kibana node"
  value       = "ssh -i ${local.ssh_private_key_path} ubuntu@${aws_instance.kibana.public_ip}"
}

output "ssh_tunnel_elasticsearch" {
  description = "SSH tunnel command to access Elasticsearch directly"
  value       = "ssh -i ${local.ssh_private_key_path} -L 9200:${aws_instance.elasticsearch.private_ip}:9200 ubuntu@${aws_instance.kibana.public_ip}"
}
