# Phase 5 resources, deliberately separated from the original Phase 1 networking.
# Before apply, inspect any changes to the existing bastion launch template/ASG.

resource "aws_security_group" "nat" {
  name        = "${var.project_name}-nat-sg"
  description = "NAT: forwarding from private subnets only"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.project_name}-nat-sg", Role = "nat" }
}

resource "aws_vpc_security_group_ingress_rule" "nat_from_private" {
  count             = length(var.private_subnet_cidrs)
  security_group_id = aws_security_group.nat.id
  description       = "Forward traffic from private CIDR"
  cidr_ipv4         = var.private_subnet_cidrs[count.index]
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_egress_rule" "nat_outbound" {
  security_group_id = aws_security_group.nat.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_instance" "nat" {
  ami                         = data.aws_ssm_parameter.bastion_ami.value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.nat.id]
  associate_public_ip_address = false
  source_dest_check           = false

  # EIP association can alter the provider's observed public-IP flag.
  # Avoid replacing a working NAT solely because of this attribute.
  lifecycle {
    ignore_changes = [associate_public_ip_address]
  }
  user_data = templatefile("${path.module}/nat-user-data.sh", {
    private_cidrs = join(" ", var.private_subnet_cidrs)
  })
  user_data_replace_on_change = true
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }
  root_block_device {
    volume_size           = 8
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }
  tags = { Name = "${var.project_name}-nat", Role = "nat" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.project_name}-nat-eip", Role = "nat" }
}

resource "aws_eip_association" "nat" {
  instance_id   = aws_instance.nat.id
  allocation_id = aws_eip.nat.id
}

resource "aws_route" "private_default_nat" {
  count                  = length(aws_route_table.private)
  route_table_id         = aws_route_table.private[count.index].id
  destination_cidr_block = "0.0.0.0/0"
  network_interface_id   = aws_instance.nat.primary_network_interface_id
}

resource "aws_security_group" "private_target" {
  name        = "${var.project_name}-private-target-sg"
  description = "Private target: SSH only from bastion security group"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.project_name}-private-target-sg", Role = "private-target" }
}

resource "aws_vpc_security_group_ingress_rule" "target_ssh_from_bastion" {
  security_group_id            = aws_security_group.private_target.id
  referenced_security_group_id = aws_security_group.bastion.id
  description                  = "SSH from the bastion security group"
  from_port                    = 22
  to_port                      = 22
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "target_outbound" {
  security_group_id = aws_security_group.private_target.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_iam_role" "private_target" {
  name = "${var.project_name}-private-target-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole", Effect = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
  tags = { Role = "private-target" }
}

resource "aws_iam_role_policy_attachment" "target_ssm_core" {
  role       = aws_iam_role.private_target.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_cloudwatch_log_group" "ssm_sessions" {
  name              = "/${var.project_name}/session-manager"
  retention_in_days = 7
  tags              = { Role = "session-logging" }
}

resource "aws_iam_role_policy" "target_ssm_logs" {
  name = "${var.project_name}-ssm-session-logs"
  role = aws_iam_role.private_target.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:DescribeLogStreams", "logs:PutLogEvents"]
      Resource = "${aws_cloudwatch_log_group.ssm_sessions.arn}:*"
      },
      {
        Effect   = "Allow"
        Action   = ["logs:DescribeLogGroups"]
        Resource = "*"
    }]
  })
}

resource "aws_iam_instance_profile" "private_target" {
  name = "${var.project_name}-private-target-profile"
  role = aws_iam_role.private_target.name
}

# This is a REGIONAL ACCOUNT DEFAULT document. Review existing document ownership
# before applying: creating it conflicts if one already exists.
resource "aws_ssm_document" "session_preferences" {
  name            = "SSM-SessionManagerRunShell"
  document_type   = "Session"
  document_format = "JSON"
  content = jsonencode({
    schemaVersion = "1.0"
    description   = "Project Session Manager shell preferences"
    sessionType   = "Standard_Stream"
    inputs = {
      cloudWatchLogGroupName      = aws_cloudwatch_log_group.ssm_sessions.name
      cloudWatchEncryptionEnabled = false
      cloudWatchStreamingEnabled  = true
      s3BucketName                = ""
      s3KeyPrefix                 = ""
      s3EncryptionEnabled         = false
      kmsKeyId                    = ""
      runAsEnabled                = false
      runAsDefaultUser            = ""
      idleSessionTimeout          = "20"
      maxSessionDuration          = "60"
      shellProfile                = { linux = "", windows = "" }
    }
  })
  tags = { Role = "session-logging" }
}

resource "aws_instance" "private_target" {
  ami                         = data.aws_ssm_parameter.bastion_ami.value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.private[0].id
  vpc_security_group_ids      = [aws_security_group.private_target.id]
  associate_public_ip_address = false
  key_name                    = aws_key_pair.bastion.key_name
  iam_instance_profile        = aws_iam_instance_profile.private_target.name
  user_data                   = file("${path.module}/private-target-user-data.sh")
  user_data_replace_on_change = true
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }
  root_block_device {
    volume_size           = 8
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }
  tags       = { Name = "${var.project_name}-private-target", Role = "private-target" }
  depends_on = [aws_iam_role_policy_attachment.target_ssm_core, aws_iam_role_policy.target_ssm_logs, aws_route.private_default_nat]
}

resource "aws_vpc_endpoint" "s3_gateway" {
  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.${var.aws_region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = aws_route_table.private[*].id
  tags              = { Name = "${var.project_name}-s3-gateway", Role = "private-access" }
}
