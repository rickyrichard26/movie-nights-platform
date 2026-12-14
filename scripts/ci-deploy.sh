#!/bin/bash
# CI helper: ci-deploy.sh deploy <tag> | rollback
# Uploads k8s/ to the artifacts bucket, then runs deploy-app.sh on the k3s server through SSM Run Command.
set -euo pipefail
PREFIX=${PREFIX:-ci-takahindangen-rick-2983}; REGION=${AWS_REGION:-us-east-1}
ACCT=$(aws sts get-caller-identity --query Account --output text)
BUCKET="$PREFIX-backups-$ACCT"
ID=$(aws ec2 describe-instances --region "$REGION" \
  --filters "Name=tag:Name,Values=$PREFIX-k3s-server" "Name=instance-state-name,Values=running" \
  --query 'Reservations[0].Instances[0].InstanceId' --output text)
[ "$ID" != "None" ] || { echo "k3s server not running"; exit 1; }

case "${1:-}" in
  deploy)
    aws s3 sync k8s "s3://$BUCKET/k8s" --delete --only-show-errors
    CMD="/usr/local/bin/deploy-app.sh ${2:?tag}" ;;
  rollback) CMD="/usr/local/bin/deploy-app.sh rollback" ;;
  *) echo "usage: $0 deploy <tag> | rollback"; exit 2 ;;
esac

CID=$(aws ssm send-command --region "$REGION" --instance-ids "$ID" --document-name AWS-RunShellScript \
  --parameters "commands=[\"$CMD\"]" --timeout-seconds 600 --query Command.CommandId --output text)
rc=0
aws ssm wait command-executed --region "$REGION" --command-id "$CID" --instance-id "$ID" || rc=$?
aws ssm get-command-invocation --region "$REGION" --command-id "$CID" --instance-id "$ID" \
  --query '[Status,StandardOutputContent,StandardErrorContent]' --output text
STATUS=$(aws ssm get-command-invocation --region "$REGION" --command-id "$CID" --instance-id "$ID" --query Status --output text)
[ "$STATUS" = "Success" ] || { echo "deploy command status: $STATUS (rc=$rc)"; exit 1; }
