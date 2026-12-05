data "aws_caller_identity" "bastion_audit" {}

locals {
  audit_bucket_name = "${var.project_name}-audit-${data.aws_caller_identity.bastion_audit.account_id}-${var.aws_region}"
  audit_trail_arn   = "arn:aws:cloudtrail:${var.aws_region}:${data.aws_caller_identity.bastion_audit.account_id}:trail/${var.project_name}-audit"
}

resource "aws_s3_bucket" "bastion_audit" {
  bucket        = local.audit_bucket_name
  force_destroy = true
  tags          = { Role = "bastion-audit-evidence" }
}

resource "aws_s3_bucket_public_access_block" "bastion_audit" {
  bucket                  = aws_s3_bucket.bastion_audit.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "bastion_audit" {
  bucket = aws_s3_bucket.bastion_audit.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "CloudTrailBucketAcl"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:GetBucketAcl"
        Resource  = aws_s3_bucket.bastion_audit.arn
        Condition = { StringEquals = { "aws:SourceArn" = local.audit_trail_arn } }
      },
      {
        Sid       = "CloudTrailWrite"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.bastion_audit.arn}/AWSLogs/${data.aws_caller_identity.bastion_audit.account_id}/*"
        Condition = {
          StringEquals = {
            "s3:x-amz-acl" = "bucket-owner-full-control"
            "aws:SourceArn" = local.audit_trail_arn
          }
        }
      }
    ]
  })
}

resource "aws_cloudtrail" "bastion_audit" {
  name                          = "${var.project_name}-audit"
  s3_bucket_name                = aws_s3_bucket.bastion_audit.id
  include_global_service_events = false
  is_multi_region_trail         = false
  enable_logging                = true
  enable_log_file_validation    = true

  event_selector {
    read_write_type           = "All"
    include_management_events = true
  }

  depends_on = [aws_s3_bucket_policy.bastion_audit]
  tags       = { Role = "bastion-audit" }
}

resource "aws_cloudwatch_log_group" "bastion_flow" {
  name              = "/${var.project_name}/vpc/flow"
  retention_in_days = 7
  tags              = { Role = "vpc-flow-audit" }
}

resource "aws_iam_role" "bastion_flow" {
  name = "${var.project_name}-flow-logs-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "vpc-flow-logs.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "bastion_flow" {
  name = "${var.project_name}-flow-logs-policy"
  role = aws_iam_role.bastion_flow.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:CreateLogStream",
        "logs:DescribeLogStreams",
        "logs:PutLogEvents"
      ]
      Resource = "${aws_cloudwatch_log_group.bastion_flow.arn}:*"
    }]
  })
}

resource "aws_flow_log" "bastion_vpc" {
  vpc_id               = aws_vpc.main.id
  traffic_type         = "ALL"
  log_destination_type = "cloud-watch-logs"
  log_destination      = aws_cloudwatch_log_group.bastion_flow.arn
  iam_role_arn         = aws_iam_role.bastion_flow.arn

  depends_on = [aws_iam_role_policy.bastion_flow]
  tags       = { Name = "${var.project_name}-vpc-flow" }
}
