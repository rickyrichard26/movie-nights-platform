#!/usr/bin/env bash
# Run in CloudShell. Only read S3. Never connect to a live MySQL server.
set -euo pipefail
export AWS_REGION=us-east-1 AWS_PAGER=""
prefix=ci-takahindangen-rick-2983
account=851725525180
bucket="$prefix-backups-$account"
key="mysql/$prefix-i-08f7a9014c2d87f1c-20261214T133503Z.sql.gz"
arn=$(aws sts get-caller-identity --query Arn --output text)
[[ $arn == arn:aws:sts::"$account":assumed-role/voclabs/* ]] || { echo "Wrong lab identity"; exit 1; }
[[ -S /var/run/docker.sock ]] || { echo "Local Docker socket unavailable"; exit 1; }
localdocker() { docker --host unix:///var/run/docker.sock "$@"; }
name="css4005-restore-$(date -u +%Y%m%d%H%M%S)-$$"
image=mysql:8.0
echo "Source: $key"
echo "Test container: $name"
SECONDS=0
cid=$(MYSQL_ROOT_PASSWORD="$(openssl rand -hex 24)" localdocker run -d --network none --name "$name" \
  --label "Project=$prefix" -e MYSQL_ROOT_PASSWORD "$image" --skip-networking)
trap 'localdocker stop --timeout 30 "$cid" >/dev/null || echo "Check test container manually: $name"' EXIT
sql() {
  localdocker exec -i "$cid" sh -c 'export MYSQL_PWD="$MYSQL_ROOT_PASSWORD"; exec mysql --protocol=socket -uroot -NB "$@"' sh "$@"
}
# During initialisation the image starts a temporary server. Wait for the final PID 1.
for ((i=0;i<90;i++)); do
  if localdocker exec "$cid" grep -qx mysqld /proc/1/comm && sql -e 'SELECT 1' >/dev/null 2>&1; then break; fi
  sleep 2
done
localdocker exec "$cid" grep -qx mysqld /proc/1/comm || { echo 'MySQL startup failed'; exit 1; }
sql -e 'SELECT VERSION()'
[[ $(sql -e "SELECT COUNT(*) FROM information_schema.schemata WHERE schema_name='movienights'") == 0 ]]
start=$SECONDS
aws s3api head-object --bucket "$bucket" --key "$key" --expected-bucket-owner "$account" --query '{Bytes:ContentLength,Date:LastModified}'
aws s3 cp "s3://$bucket/$key" - --only-show-errors | gzip -dc | sql
sql -e 'SELECT COUNT(*) FROM movienights.items; SELECT id,title,attachment_name FROM movienights.items WHERE id=1'
matches=$(sql -e "SELECT COUNT(*) FROM movienights.items WHERE id=1 AND title='Interstellar Movie Night' AND attachment_name='movie-night-ticket.txt' AND attachment_key='items/1/f6794442d8854beba6a9f1c0d2d6220d'")
[[ $matches == 1 ]] || { echo 'FAIL: expected event and attachment metadata not found'; exit 1; }
end=$SECONDS
echo "PASS: isolated SQL restore and event 1 metadata verified"
echo "Download, import and verification: $((end-start)) seconds"
echo "Including container setup: $end seconds (not full service RTO)"
echo "Test container will stop. Its volume is retained for approved cleanup."
