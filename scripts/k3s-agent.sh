# ---- k3s agent (ASG): joins at boot, token from SSM ----
base_setup
TOKEN=$(ssm_get "$K3S_TOKEN_PARAM")
AZ=$(imds placement/availability-zone)
for _ in $(seq 1 90); do curl -ksf "https://$SERVER_IP:6443/ping" >/dev/null && break; echo "waiting for k3s server"; sleep 10; done
retry 5 bash -c "curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION='$K3S_VERSION' K3S_URL='https://$SERVER_IP:6443' K3S_TOKEN='$TOKEN' \
  INSTALL_K3S_EXEC='agent --node-ip $(imds local-ipv4) --node-label topology.kubernetes.io/zone=$AZ' sh -"
unset TOKEN
echo "k3s agent joined from $AZ"
