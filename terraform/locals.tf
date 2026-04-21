# -----------------------------------------------------------------------------
# Locals — shared naming, tagging, and computed values
# -----------------------------------------------------------------------------

locals {
  name_prefix = "${var.project_name}-${var.environment}"

  common_tags = merge(
    {
      Name        = local.name_prefix
      Team        = "devops"
      Component   = "logging"
      Environment = var.environment
      ManagedBy   = "terraform"
      Project     = var.project_name
    },
    var.extra_tags,
  )

  azs = slice(data.aws_availability_zones.available.names, 0, 2)

  snapshot_bucket = var.snapshot_bucket_name != "" ? var.snapshot_bucket_name : "${local.name_prefix}-es-snapshots-${data.aws_caller_identity.current.account_id}"

  snapshot_schedule_parts = split(" ", trimspace(var.snapshot_schedule))
  snapshot_schedule_quartz = length(local.snapshot_schedule_parts) == 5 ? format(
    "0 %s %s %s %s %s",
    local.snapshot_schedule_parts[0],
    local.snapshot_schedule_parts[1],
    local.snapshot_schedule_parts[4] == "*" ? local.snapshot_schedule_parts[2] : "?",
    local.snapshot_schedule_parts[3],
    local.snapshot_schedule_parts[4] == "*" ? "?" : local.snapshot_schedule_parts[4],
  ) : var.snapshot_schedule

  ssh_private_key_path = var.key_name == "" ? local_file.private_key[0].filename : (
    var.private_key_path != "" ? var.private_key_path : "<path-to-private-key>"
  )
}
