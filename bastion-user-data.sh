#!/bin/bash
set -euo pipefail

exec > >(tee -a /var/log/bastion-bootstrap.log) 2>&1

echo "Starting bastion bootstrap"

# Install the hardening script embedded by Terraform.
echo '${hardening_script_b64}' | base64 -d \
  > /usr/local/sbin/bastion-hardening.sh

chmod 700 /usr/local/sbin/bastion-hardening.sh

# Apply and verify Linux hardening.
echo "Starting Linux hardening"
/bin/bash /usr/local/sbin/bastion-hardening.sh

echo "Linux hardening completed"

# Retrieve the instance identity through IMDSv2.
TOKEN=$(curl -fsS -X PUT \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" \
  http://169.254.169.254/latest/api/token)

INSTANCE_ID=$(curl -fsS \
  -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/instance-id)

# Reassociate the Elastic IP on every new instance.
EIP_ATTACHED=false

for attempt in $(seq 1 30); do
  if aws ec2 associate-address \
    --instance-id "$INSTANCE_ID" \
    --allocation-id "${allocation_id}" \
    --region "${region}"; then
    EIP_ATTACHED=true
    echo "Elastic IP association succeeded"
    break
  fi

  echo "EIP attempt $attempt failed; retrying"
  sleep 10
done

if [[ "$EIP_ATTACHED" != true ]]; then
  echo "ERROR: Elastic IP association failed"
  exit 1
fi

# Install and configure WireGuard after network setup.
echo "Starting WireGuard bootstrap"

echo '${wireguard_script_b64}' | base64 -d   > /usr/local/sbin/bastion-wireguard.sh

chmod 700 /usr/local/sbin/bastion-wireguard.sh

/bin/bash /usr/local/sbin/bastion-wireguard.sh

echo "WireGuard bootstrap completed successfully"
# Start CloudWatch collection after SSH hardening and WireGuard are configured.
echo '${monitoring_script_b64}' | base64 -d > /usr/local/sbin/bastion-monitoring.sh
chmod 700 /usr/local/sbin/bastion-monitoring.sh
/bin/bash /usr/local/sbin/bastion-monitoring.sh '${region}' '${ssh_log_group}' '${vpn_log_group}'
echo "Bastion bootstrap completed successfully"
