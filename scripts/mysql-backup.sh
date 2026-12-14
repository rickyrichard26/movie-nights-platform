#!/bin/bash
# Logical backup -> S3 (lifecycle keeps backup_retention_days). Only the writable node dumps.
set -euo pipefail
CNF=/etc/mysql/admin.cnf
RO=$(mysql --defaults-extra-file=$CNF -N -e 'SELECT @@global.read_only')
[ "$RO" = "0" ] || { echo "read-only node, skipping"; exit 0; }
KEY="mysql/$(hostname)-$(date -u +%Y%m%dT%H%M%SZ).sql.gz"
mysqldump --defaults-extra-file=$CNF --single-transaction --no-tablespaces --routines --triggers \
  --set-gtid-purged=OFF --databases movienights | gzip -9 | aws s3 cp - "s3://$BACKUP_BUCKET/$KEY" --only-show-errors
echo "backup uploaded: s3://$BACKUP_BUCKET/$KEY"
