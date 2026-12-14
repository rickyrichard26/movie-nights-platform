#!/bin/bash
# FALLBACK if the lab blocks Data Lifecycle Manager (set enable_dlm=false). Run from cron/systemd timer
# on any host with ec2:CreateSnapshot/DeleteSnapshot. Tags + 30-day retention mirror the DLM policy.
set -euo pipefail
PREFIX=${PREFIX:-ci-takahindangen-rick-2983}; RETENTION_DAYS=${RETENTION_DAYS:-30}; REGION=${REGION:-us-east-1}
for v in $(aws ec2 describe-volumes --region "$REGION" --filters "Name=tag:Backup,Values=$PREFIX-mysql" --query 'Volumes[].VolumeId' --output text); do
  aws ec2 create-snapshot --region "$REGION" --volume-id "$v" --description "$PREFIX mysql $(date -u +%FT%TZ)" \
    --tag-specifications "ResourceType=snapshot,Tags=[{Key=Project,Value=$PREFIX},{Key=SnapshotCreator,Value=script}]" >/dev/null
done
CUT=$(date -u -d "-$RETENTION_DAYS days" +%s)
aws ec2 describe-snapshots --region "$REGION" --owner-ids self --filters "Name=tag:Project,Values=$PREFIX" "Name=tag:SnapshotCreator,Values=script" \
  --query 'Snapshots[].[SnapshotId,StartTime]' --output text | while read -r id ts; do
  [ "$(date -u -d "$ts" +%s)" -lt "$CUT" ] && aws ec2 delete-snapshot --region "$REGION" --snapshot-id "$id"
done
