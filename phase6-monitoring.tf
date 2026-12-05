# Phase 6B: Bastion SSH and WireGuard operational monitoring.
# No email endpoint is embedded. Supply var.monitoring_email privately when ready.
resource "aws_cloudwatch_log_group" "bastion_ssh" {
  name              = "/${var.project_name}/bastion/ssh"
  retention_in_days = 7
  tags              = { Role = "security-ssh-logging" }
}

resource "aws_cloudwatch_log_group" "bastion_vpn" {
  name              = "/${var.project_name}/bastion/wireguard"
  retention_in_days = 7
  tags              = { Role = "vpn-monitoring" }
}

resource "aws_iam_role_policy" "bastion_cloudwatch" {
  name = "${var.project_name}-bastion-cloudwatch-logs"
  role = aws_iam_role.bastion.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = ["logs:CreateLogStream", "logs:DescribeLogStreams", "logs:PutLogEvents"]
        Resource = [
          "${aws_cloudwatch_log_group.bastion_ssh.arn}:*",
          "${aws_cloudwatch_log_group.bastion_vpn.arn}:*"
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["logs:DescribeLogGroups"]
        Resource = "*"
      }
    ]
  })
}

resource "aws_sns_topic" "bastion_operations" {
  name = "${var.project_name}-operations-alerts"
  tags = { Role = "bastion-operations-alerts" }
}

variable "monitoring_email" {
  description = "Optional email recipient for Phase 6 alerts; use TF_VAR_monitoring_email or a private tfvars file"
  type        = string
  default     = ""
}

resource "aws_sns_topic_subscription" "bastion_email" {
  count     = trimspace(var.monitoring_email) == "" ? 0 : 1
  topic_arn = aws_sns_topic.bastion_operations.arn
  protocol  = "email"
  endpoint  = var.monitoring_email
}

resource "aws_cloudwatch_log_metric_filter" "ssh_failures" {
  name           = "${var.project_name}-ssh-failed-publickey"
  log_group_name = aws_cloudwatch_log_group.bastion_ssh.name
  pattern        = "\"Failed publickey\""
  metric_transformation {
    name      = "FailedSshPublickey"
    namespace = "BastionSecurity"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "ssh_failure_burst" {
  alarm_name          = "${var.project_name}-ssh-failure-burst"
  alarm_description   = "Three failed SSH public-key attempts in five minutes"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "FailedSshPublickey"
  namespace           = "BastionSecurity"
  period              = 300
  statistic           = "Sum"
  threshold           = 3
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.bastion_operations.arn]
}

resource "aws_cloudwatch_log_metric_filter" "vpn_stale" {
  name           = "${var.project_name}-wireguard-stale"
  log_group_name = aws_cloudwatch_log_group.bastion_vpn.name
  pattern        = "\"WIREGUARD_STALE\""
  metric_transformation {
    name          = "StaleWireGuardHandshake"
    namespace     = "BastionSecurity"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_metric_alarm" "vpn_stale" {
  alarm_name          = "${var.project_name}-vpn-stale"
  alarm_description   = "Handshake older than 10 minutes after previously working; may mean idle VPN client"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "StaleWireGuardHandshake"
  namespace           = "BastionSecurity"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.bastion_operations.arn]
}

resource "aws_cloudwatch_metric_alarm" "bastion_capacity" {
  alarm_name          = "${var.project_name}-asg-unavailable"
  alarm_description   = "No healthy in-service bastion instance reported by ASG"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 2
  metric_name         = "GroupInServiceInstances"
  namespace           = "AWS/AutoScaling"
  period              = 60
  statistic           = "Minimum"
  threshold           = 1
  dimensions          = { AutoScalingGroupName = aws_autoscaling_group.bastion.name }
  treat_missing_data  = "missing"
  alarm_actions       = [aws_sns_topic.bastion_operations.arn]
}
