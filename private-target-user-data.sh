#!/bin/bash
set -euo pipefail
exec > >(tee -a /var/log/private-target-bootstrap.log) 2>&1
# The AWS AL2023 AMI normally includes SSM Agent; verify and enable it.
if ! systemctl list-unit-files amazon-ssm-agent.service --no-legend | grep -q amazon-ssm-agent; then
  echo 'ERROR: amazon-ssm-agent systemd unit missing' >&2
  exit 1
fi
systemctl enable --now amazon-ssm-agent
systemctl is-active --quiet amazon-ssm-agent
# Existing EC2 keypair enables the separate SSH jump-host method.
