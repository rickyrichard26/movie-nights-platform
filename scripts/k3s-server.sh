# ---- k3s server (control plane). Runs k3s as root (kubelet requires it); app pods run non-root ----
base_setup
env | grep -E '^(PREFIX|REGION|SSM_BASE|FILES_BUCKET|ARTIFACTS_BUCKET|ECR_REPO|SERVER_IP)=' >/etc/movienights.env
chmod 600 /etc/movienights.env
chmod 0755 /usr/local/bin/deploy-app.sh

TOKEN=$(ssm_get "$K3S_TOKEN_PARAM")
AZ=$(imds placement/availability-zone)
mkdir -p /var/lib/rancher/k3s/server/manifests
cat >/var/lib/rancher/k3s/server/manifests/traefik-config.yaml <<'Y'
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: traefik
  namespace: kube-system
spec:
  valuesContent: |-
    service:
      type: NodePort
    ports:
      web:
        nodePort: 30080
    deployment:
      replicas: 2
Y
retry 5 bash -c "curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION='$K3S_VERSION' K3S_TOKEN='$TOKEN' \
  INSTALL_K3S_EXEC='server --disable servicelb --write-kubeconfig-mode 600 --tls-san $SERVER_IP --node-ip $(imds local-ipv4) --node-label topology.kubernetes.io/zone=$AZ' sh -"
unset TOKEN
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
for _ in $(seq 1 60); do kubectl get nodes 2>/dev/null | grep -q ' Ready' && break; sleep 5; done
kubectl create namespace movienights --dry-run=client -o yaml | kubectl apply -f -

# image-pull secret for ECR (token lives 12 h) is refreshed every 6 h
cat >/etc/systemd/system/ecr-refresh.service <<'U'
[Unit]
Description=Refresh ECR pull secret
[Service]
Type=oneshot
ExecStart=/usr/local/bin/deploy-app.sh --refresh-ecr
U
cat >/etc/systemd/system/ecr-refresh.timer <<'U'
[Unit]
Description=ECR pull secret every 6h
[Timer]
OnBootSec=1min
OnUnitActiveSec=6h
[Install]
WantedBy=timers.target
U
systemctl daemon-reload
systemctl enable --now ecr-refresh.timer
echo "k3s server ready"
