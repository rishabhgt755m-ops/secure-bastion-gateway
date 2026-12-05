#!/bin/bash
set -euo pipefail
REGION="$1"
SSH_GROUP="$2"
VPN_GROUP="$3"

# AL2023 uses journald by default; rsyslog is needed for /var/log/secure.
dnf install -y rsyslog amazon-cloudwatch-agent
# The default AL2023 rsyslog configuration already routes authpriv
# to /var/log/secure; avoid a second rule and duplicate records.
rm -f /etc/rsyslog.d/30-bastion-auth.conf

# Record public-key authentication failures for the CloudWatch filter.
mkdir -p /etc/ssh/sshd_config.d
cat >/etc/ssh/sshd_config.d/01-bastion-auth-logging.conf <<'CONF'
LogLevel VERBOSE
CONF
sshd -t
systemctl reload sshd
systemctl enable --now rsyslog
systemctl restart rsyslog
touch /var/log/secure
chmod 0600 /var/log/secure

# Poll metadata only: no private keys, config dumps or peer identities in logs.
cat >/usr/local/sbin/bastion-wireguard-health.sh <<'SCRIPT'
#!/bin/bash
set -euo pipefail
if ! systemctl is-active --quiet wg-quick@wg0; then
  echo 'WIREGUARD_SERVICE_DOWN'
  exit 0
fi
latest=$(wg show wg0 latest-handshakes | awk 'BEGIN {max=0} {if ($2>max) max=$2} END {print max}')
now=$(date +%s)
if [[ "$latest" == "0" ]]; then
  echo 'WIREGUARD_NO_HANDSHAKE_YET'
elif (( now - latest > 600 )); then
  echo "WIREGUARD_STALE handshake_age_seconds=$((now-latest))"
else
  echo "WIREGUARD_HEALTHY handshake_age_seconds=$((now-latest))"
fi
SCRIPT
chmod 700 /usr/local/sbin/bastion-wireguard-health.sh
cat >/etc/systemd/system/bastion-wireguard-health.service <<'SERVICE'
[Unit]
Description=Check WireGuard handshake freshness
After=wg-quick@wg0.service
[Service]
Type=oneshot
ExecStart=/bin/bash -c '/usr/local/sbin/bastion-wireguard-health.sh >> /var/log/bastion-wireguard-health.log 2>&1'
SERVICE
cat >/etc/systemd/system/bastion-wireguard-health.timer <<'TIMER'
[Unit]
Description=Periodic WireGuard handshake monitoring
[Timer]
OnBootSec=3min
OnUnitActiveSec=1min
Unit=bastion-wireguard-health.service
[Install]
WantedBy=timers.target
TIMER
systemctl daemon-reload
systemctl enable --now bastion-wireguard-health.timer
systemctl start bastion-wireguard-health.service

# CloudWatch Agent streams files; log groups are pre-created by Terraform.
mkdir -p /opt/aws/amazon-cloudwatch-agent/etc
python3 - "$REGION" "$SSH_GROUP" "$VPN_GROUP" <<'PYTHON'
import json, sys
region, ssh_group, vpn_group = sys.argv[1:]
config = {"agent": {"region": region, "run_as_user": "root"},
          "logs": {"logs_collected": {"files": {"collect_list": [
             {"file_path": "/var/log/secure", "log_group_name": ssh_group,
              "log_stream_name": "{instance_id}/sshd", "timezone": "UTC"},
             {"file_path": "/var/log/bastion-wireguard-health.log", "log_group_name": vpn_group,
              "log_stream_name": "{instance_id}/wireguard", "timezone": "UTC"}
          ]}}}}
with open('/opt/aws/amazon-cloudwatch-agent/etc/bastion.json', 'w') as fp:
    json.dump(config, fp)
PYTHON
/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
    -a fetch-config -m ec2 -s \
    -c file:/opt/aws/amazon-cloudwatch-agent/etc/bastion.json
systemctl is-active --quiet amazon-cloudwatch-agent
