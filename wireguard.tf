# Persist WireGuard server identity across bastion replacements.
resource "aws_ssm_parameter" "wireguard_server_key" {
  name        = "/${var.project_name}/wireguard/server-private-key"
  description = "WireGuard server private key for the bastion"
  type        = "SecureString"
  tier        = "Standard"

  value_wo = trimspace(file(pathexpand(
    "~/bastion-private-evidence/phase4/wireguard/server.key"
  )))
  value_wo_version = 1

  tags = {
    Name = "${var.project_name}-wireguard-server-key"
  }
}
