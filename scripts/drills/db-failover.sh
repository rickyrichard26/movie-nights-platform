#!/bin/bash
# DB failover drill (RTO 30 min, RPO 4 h). Run from a laptop with AWS creds (Learner Lab) :
#   ./db-failover.sh            stops the primary, promotes the replica, repoints the app, prints timings
set -euo pipefail
PREFIX=${PREFIX:-ci-takahindangen-rick-2983}; REGION=${AWS_REGION:-us-east-1}
inst() { aws ec2 describe-instances --region "$REGION" --filters "Name=tag:Name,Values=$PREFIX-$1" "Name=instance-state-name,Values=running,pending,stopped" --query 'Reservations[0].Instances[0].InstanceId' --output text; }
run() { # run <instance> <command>  -> waits and prints output
  local cid; cid=$(aws ssm send-command --region "$REGION" --instance-ids "$1" --document-name AWS-RunShellScript --parameters "commands=[\"$2\"]" --query Command.CommandId --output text)
  aws ssm wait command-executed --region "$REGION" --command-id "$cid" --instance-id "$1" || true
  aws ssm get-command-invocation --region "$REGION" --command-id "$cid" --instance-id "$1" --query 'StandardOutputContent' --output text
}
PRIMARY=$(inst mysql-primary); REPLICA=$(inst mysql-replica); SERVER=$(inst k3s-server)
REPLICA_IP=$(aws ec2 describe-instances --region "$REGION" --instance-ids "$REPLICA" --query 'Reservations[0].Instances[0].PrivateIpAddress' --output text)
echo "replica status BEFORE (lag = potential data loss):"; run "$REPLICA" "mysql --defaults-extra-file=/etc/mysql/admin.cnf -e 'SHOW REPLICA STATUS\\\\G' | grep -E 'Seconds_Behind|Replica_IO_Running|Replica_SQL_Running:'"
T0=$(date +%s); echo "T0 $(date -u +%T): stopping primary $PRIMARY"
aws ec2 stop-instances --region "$REGION" --instance-ids "$PRIMARY" >/dev/null
echo "promoting replica"
run "$REPLICA" "mysql --defaults-extra-file=/etc/mysql/admin.cnf -e 'STOP REPLICA; RESET REPLICA ALL; SET PERSIST super_read_only=OFF; SET PERSIST read_only=OFF;' && mysql --defaults-extra-file=/etc/mysql/admin.cnf -e 'SELECT @@read_only, @@super_read_only'"
echo "pointing the app at $REPLICA_IP"
aws ssm put-parameter --region "$REGION" --name "/$PREFIX/db/host" --value "$REPLICA_IP" --type String --overwrite >/dev/null
run "$SERVER" "/usr/local/bin/deploy-app.sh --refresh-ecr; export KUBECONFIG=/etc/rancher/k3s/k3s.yaml; kubectl -n movienights get cm app-config -o yaml | sed -E 's/@[0-9.]+:3306/@$REPLICA_IP:3306/' | kubectl apply -f - && kubectl -n movienights rollout restart deploy/movie-nights && kubectl -n movienights rollout status deploy/movie-nights --timeout=300s"
T1=$(date +%s); echo "FAILOVER DONE in $((T1 - T0)) s (RTO budget: 1800 s)"
echo "To fail back: start the old primary, rebuild it as a replica (docs/RUNBOOK.md)."
