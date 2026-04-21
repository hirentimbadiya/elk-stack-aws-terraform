# -----------------------------------------------------------------------------
# IAM — Instance profiles for EC2 nodes
# -----------------------------------------------------------------------------

# --- Elasticsearch IAM role (S3 snapshots + CloudWatch) ---
resource "aws_iam_role" "elasticsearch" {
  name = "${local.name_prefix}-es-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-es-role" })
}

resource "aws_iam_role_policy" "elasticsearch" {
  name = "${local.name_prefix}-es-policy"
  role = aws_iam_role.elasticsearch.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "S3Snapshots"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = [aws_s3_bucket.snapshots.arn, "${aws_s3_bucket.snapshots.arn}/*"]
      },
      {
        Sid      = "CloudWatchLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
        Resource = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:*"
      },
      {
        Sid      = "CloudWatchMetrics"
        Effect   = "Allow"
        Action   = ["cloudwatch:PutMetricData"]
        Resource = "*"
      },
    ]
  })
}

resource "aws_iam_instance_profile" "elasticsearch" {
  name = "${local.name_prefix}-es-profile"
  role = aws_iam_role.elasticsearch.name

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-es-profile" })
}

# --- Logstash IAM role (CloudWatch only) ---
resource "aws_iam_role" "logstash" {
  name = "${local.name_prefix}-ls-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-ls-role" })
}

resource "aws_iam_role_policy" "logstash" {
  name = "${local.name_prefix}-ls-policy"
  role = aws_iam_role.logstash.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "CloudWatchLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
        Resource = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:*"
      },
      {
        Sid      = "CloudWatchMetrics"
        Effect   = "Allow"
        Action   = ["cloudwatch:PutMetricData"]
        Resource = "*"
      },
    ]
  })
}

resource "aws_iam_instance_profile" "logstash" {
  name = "${local.name_prefix}-ls-profile"
  role = aws_iam_role.logstash.name

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-ls-profile" })
}

# --- Kibana IAM role (CloudWatch only) ---
resource "aws_iam_role" "kibana" {
  name = "${local.name_prefix}-kb-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-kb-role" })
}

resource "aws_iam_role_policy" "kibana" {
  name = "${local.name_prefix}-kb-policy"
  role = aws_iam_role.kibana.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "CloudWatchLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
        Resource = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:*"
      },
      {
        Sid      = "CloudWatchMetrics"
        Effect   = "Allow"
        Action   = ["cloudwatch:PutMetricData"]
        Resource = "*"
      },
    ]
  })
}

resource "aws_iam_instance_profile" "kibana" {
  name = "${local.name_prefix}-kb-profile"
  role = aws_iam_role.kibana.name

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-kb-profile" })
}
