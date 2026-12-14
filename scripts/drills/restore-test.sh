#!/bin/bash
# Restore test - run as root ON a DB node (Session Manager):  sudo ./restore-test.sh
# Restores the newest logical backup from S3 into a FRESH database and counts rows; prints elapsed seconds vs RTO.
set -euo pipefail
. /etc/default/movienights-db 2>/dev/null || true
BUCKET=${BACKUP_BUCKET:?export BACKUP_BUCKET=<prefix>-backups-<account>}
T0=$(date +%s)
KEY=$(aws s3 ls "s3://$BUCKET/mysql/" | sort | tail -1 | awk '{print $4}')
echo "restoring $KEY"
aws s3 cp "s3://$BUCKET/mysql/$KEY" - | gunzip | sed 's/`movienights`/`restore_test`/g;s/^USE .*/USE `restore_test`;/' >/tmp/restore.sql
mysql -e 'DROP DATABASE IF EXISTS restore_test'
mysql </tmp/restore.sql
mysql -e 'SELECT COUNT(*) AS restored_items FROM restore_test.items'
T1=$(date +%s); echo "RESTORE took $((T1 - T0)) s (RTO budget: 1800 s)"
mysql -e 'DROP DATABASE restore_test'; rm -f /tmp/restore.sql
