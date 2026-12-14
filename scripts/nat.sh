#!/bin/bash
# NAT instance (ADR 0001): masquerade for the app + db private subnets. Runs in the public subnet.
set -eux
export DEBIAN_FRONTEND=noninteractive
echo 'net.ipv4.ip_forward=1' >/etc/sysctl.d/99-nat.conf
sysctl --system
IF=$(ip -o -4 route show to default | awk '{print $5}' | head -1)
echo iptables-persistent iptables-persistent/autosave_v4 boolean true | debconf-set-selections
echo iptables-persistent iptables-persistent/autosave_v6 boolean false | debconf-set-selections
apt-get update -y
apt-get install -y iptables-persistent unattended-upgrades
iptables -t nat -C POSTROUTING -o "$IF" -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -o "$IF" -j MASQUERADE
netfilter-persistent save
systemctl disable --now ssh ssh.socket 2>/dev/null || true
