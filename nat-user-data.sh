#!/bin/bash
set -euo pipefail
exec > >(tee -a /var/log/nat-bootstrap.log) 2>&1

# Persistent IPv4 forwarding, required for an EC2 NAT instance.
cat >/etc/sysctl.d/99-project-nat.conf <<'CONF'
net.ipv4.ip_forward=1
CONF
sysctl --system

# Amazon Linux 2023: use iptables-nft (iptables frontend to nftables).
dnf install -y iptables-nft
WAN_IF="$(ip -4 route show default | awk 'NR==1 {print $5}')"
test -n "$WAN_IF"

cat >/usr/local/sbin/apply-project-nat.sh <<'SCRIPT'
#!/bin/bash
set -euo pipefail
WAN_IF="$(ip -4 route show default | awk 'NR==1 {print $5}')"
for cidr in ${private_cidrs}; do
  iptables -t nat -C POSTROUTING -s "$cidr" -o "$WAN_IF" -j MASQUERADE 2>/dev/null || \
    iptables -t nat -A POSTROUTING -s "$cidr" -o "$WAN_IF" -j MASQUERADE
done
SCRIPT
chmod 700 /usr/local/sbin/apply-project-nat.sh
cat >/etc/systemd/system/project-nat.service <<'UNIT'
[Unit]
Description=Project NAT IPv4 masquerading
Wants=network-online.target
After=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/apply-project-nat.sh
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now project-nat.service
sysctl -n net.ipv4.ip_forward
iptables -t nat -S POSTROUTING
