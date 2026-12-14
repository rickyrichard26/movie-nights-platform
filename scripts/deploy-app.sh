#!/bin/bash
# Runs ON the k3s server (invoked by CI through SSM Run Command, or by hand via Session Manager).
#   deploy-app.sh <image-tag>    render manifests, create secrets from SSM, apply, wait for rollout
#   deploy-app.sh rollback       kubectl rollout undo
#   deploy-app.sh --refresh-ecr  refresh the ECR pull secret only
set -euo pipefail
set -a; . /etc/movienights.env; set +a
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml AWS_DEFAULT_REGION="$REGION"
NS=movienights
K=/usr/local/bin/kubectl

refresh_ecr() {
  $K create namespace $NS --dry-run=client -o yaml | $K apply -f - >/dev/null
  local pw; pw=$(aws ecr get-login-password --region "$REGION")
  $K -n $NS create secret docker-registry ecr-pull --docker-server="${ECR_REPO%%/*}" \
    --docker-username=AWS --docker-password="$pw" --dry-run=client -o yaml | $K apply -f - >/dev/null
}

case "${1:-}" in
  --refresh-ecr) refresh_ecr; exit 0 ;;
  rollback)
    $K -n $NS rollout undo deploy/movie-nights
    $K -n $NS rollout status deploy/movie-nights --timeout=300s
    exit 0 ;;
  "") echo "usage: $0 <image-tag>|rollback|--refresh-ecr"; exit 2 ;;
esac

TAG="$1"
refresh_ecr
mkdir -p /opt/movienights && aws s3 sync "s3://$ARTIFACTS_BUCKET/k8s" /opt/movienights/k8s --delete --only-show-errors
DB_HOST=$(aws ssm get-parameter --name "$SSM_BASE/db/host" --query Parameter.Value --output text)
get() { aws ssm get-parameter --with-decryption --name "$SSM_BASE/$1" --query Parameter.Value --output text; }

# Secret is created at deploy time from the secret store; never stored in git
$K -n $NS create secret generic app-secrets \
  --from-literal=SECRET_KEY="$(get app/secret_key)" \
  --from-literal=DB_PASSWORD="$(get db/app_rw_password)" \
  --dry-run=client -o yaml | $K apply -f -

OUT=$(mktemp -d)
for f in /opt/movienights/k8s/*.yaml; do
  sed -e "s|__IMAGE__|$ECR_REPO:$TAG|g" -e "s|__BUCKET__|$FILES_BUCKET|g" -e "s|__DB_HOST__|$DB_HOST|g" \
      -e "s|__VERSION__|$TAG|g" -e "s|__GIT_SHA__|$TAG|g" "$f" >"$OUT/$(basename "$f")"
done
$K apply -f "$OUT"
[ -d /opt/movienights/k8s/monitoring ] && $K apply -f /opt/movienights/k8s/monitoring
rm -rf "$OUT"
$K -n $NS rollout status deploy/movie-nights --timeout=300s
$K -n $NS get pods -o wide
