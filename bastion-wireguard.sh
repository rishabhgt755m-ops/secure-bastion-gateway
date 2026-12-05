#!/bin/bash
set -euo pipefail

echo "Starting WireGuard installation"

# Install WireGuard userspace utilities on Amazon Linux 2023.
dnf install -y wireguard-tools

# Verify the required commands exist.
command -v wg
command -v wg-quick

# Prepare the protected configuration directory.
install -d -m 700 /etc/wireguard

echo "WireGuard installation prerequisites verified"

# Retrieve the existing server identity securely.
echo "Retrieving WireGuard server identity"

umask 077

KEY_RETRIEVED=false

for attempt in $(seq 1 12); do
  if aws ssm get-parameter \
    --name "${parameter_name}" \
    --region "${region}" \
    --with-decryption \
    --query 'Parameter.Value' \
    --output text \
    > /etc/wireguard/server.key.tmp; then

    if wg pubkey < /etc/wireguard/server.key.tmp > /dev/null 2>&1; then
      install -m 600 /etc/wireguard/server.key.tmp /etc/wireguard/server.key
      rm -f /etc/wireguard/server.key.tmp
      KEY_RETRIEVED=true
      break
    fi
  fi

  rm -f /etc/wireguard/server.key.tmp

  echo "Parameter retrieval attempt $attempt failed"
  sleep 5
done

if [[ "$KEY_RETRIEVED" != true ]] || [[ ! -s /etc/wireguard/server.key ]]; then
  rm -f /etc/wireguard/server.key
  echo "ERROR: WireGuard server key retrieval failed"
  exit 1
fi

chmod 600 /etc/wireguard/server.key

echo "WireGuard server identity retrieved successfully"

# Create the WireGuard server configuration.
cat > /etc/wireguard/wg0.conf <<WGCONF
[Interface]
Address = 10.253.77.1/24
ListenPort = 51820
PrivateKey = $(cat /etc/wireguard/server.key)

[Peer]
PublicKey = ${client_public_key}
AllowedIPs = 10.253.77.2/32
WGCONF

chmod 600 /etc/wireguard/wg0.conf

echo "WireGuard tunnel configuration prepared"

# Allow incoming WireGuard connections.
firewall-cmd --permanent --zone=public --add-port=51820/udp
firewall-cmd --reload

# Verify WireGuard UDP is permitted.
firewall-cmd --zone=public --query-port=51820/udp

echo "WireGuard firewall port verified"

# Use a dedicated firewall zone for VPN traffic.
if ! firewall-cmd --permanent --get-zones | tr ' ' '\n' | grep -qx wireguard; then
  firewall-cmd --permanent --new-zone=wireguard
fi

firewall-cmd --permanent --zone=wireguard --add-interface=wg0
firewall-cmd --permanent --zone=wireguard --add-service=ssh
firewall-cmd --reload

# Verify VPN interface assignment and SSH allowance.
firewall-cmd --permanent --zone=wireguard --query-interface=wg0
firewall-cmd --zone=wireguard --query-service=ssh

# Enable and start WireGuard.
systemctl enable --now wg-quick@wg0

# Verify the service and tunnel interface.
systemctl is-active --quiet wg-quick@wg0
ip link show wg0 > /dev/null

echo "WireGuard service started and verified"
