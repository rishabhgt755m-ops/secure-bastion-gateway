#!/bin/bash
set -euo pipefail

echo "Starting Linux hardening"

# 1. SELinux: persistent enforcing configuration.
sed -i 's/^SELINUX=.*/SELINUX=enforcing/' /etc/selinux/config

# 2. firewalld: install and permit SSH.
dnf install -y firewalld

firewall-offline-cmd --zone=public --add-service=ssh
if [[ "$(firewall-offline-cmd --get-default-zone)" != "public" ]]; then
  firewall-offline-cmd --set-default-zone=public
fi

# Remove services not needed by this IPv4 bastion.
for service in mdns dhcpv6-client; do
  if firewall-offline-cmd --zone=public --query-service="$service"; then
    firewall-offline-cmd --zone=public --remove-service-from-zone="$service"
  fi
done

# Disable same-zone forwarding until VPN routing is configured.
systemctl enable --now firewalld
# Disable unnecessary same-zone forwarding.
# Apply this through the running firewalld service.
firewall-cmd --permanent --zone=public --remove-forward
firewall-cmd --reload


# Verify firewall service and SSH allowance.
systemctl is-active --quiet firewalld
test "$(firewall-cmd --get-default-zone)" = "public"
firewall-cmd --zone=public --query-service=ssh

echo "Firewall configuration verified"

# 3. SSH: key-only authentication and no root login.
mkdir -p /etc/ssh/sshd_config.d

cat > /etc/ssh/sshd_config.d/01-bastion-hardening.conf <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
PubkeyAuthentication yes
EOF

# Check SSH syntax.
sshd -t

# Verify the effective SSH configuration.
SSHD_CONFIG=$(sshd -T)

for setting in \
  "passwordauthentication no" \
  "kbdinteractiveauthentication no" \
  "permitrootlogin no" \
  "pubkeyauthentication yes"
do
  if ! grep -Fqx "$setting" <<< "$SSHD_CONFIG"; then
    echo "ERROR: SSH setting not enforced: $setting"
    exit 1
  fi
done

# Apply SSH configuration without stopping the service.
systemctl reload sshd
systemctl is-active --quiet sshd

echo "SSH hardening verified"

# 4. Activate SELinux enforcement.
setenforce 1

if [[ "$(getenforce)" != "Enforcing" ]]; then
  echo "ERROR: SELinux is not enforcing"
  exit 1
fi

echo "SELinux enforcing verified"
echo "Linux hardening completed successfully"
