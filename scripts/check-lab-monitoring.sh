#!/usr/bin/env bash
# CSS4005 monitoring evidence. Read-only AWS/Kubernetes queries, no log bodies.
set -euo pipefail
export AWS_REGION=us-east-1 AWS_PAGER=""
p=ci-takahindangen-rick-2983
server=i-0ba39554dc2832ffd
[[ $(aws sts get-caller-identity --query Arn --output text) == arn:aws:sts::851725525180:assumed-role/voclabs/* ]] || exit 1
echo "Project $p | $(date -u)"
echo "ASG members"
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$p-agents" --query 'AutoScalingGroups[].Instances[].[InstanceId,HealthStatus,LifecycleState,AvailabilityZone]' --output table
echo "EC2 states in project VPC"
aws ec2 describe-instances --filters Name=vpc-id,Values=vpc-04dc7007fb348adc6 --query 'Reservations[].Instances[].[InstanceId,State.Name,Placement.AvailabilityZone]' --output table
echo "Recent ASG actions"
aws autoscaling describe-scaling-activities --auto-scaling-group-name "$p-agents" --max-items 6 --query 'Activities[].[StatusCode,Description,Cause]' --output json || echo 'Activity history unavailable'
echo "ALB targets"
tg=$(aws elbv2 describe-target-groups --names "$p-tg" --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 describe-target-health --target-group-arn "$tg" --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason]' --output table
for g in app mysql bootstrap; do
  echo "$g: latest stream names and last ingestion timestamps (ms)"
  aws logs describe-log-streams --log-group-name "/$p/$g" --order-by LastEventTime --descending --no-paginate --limit 3 --query 'logStreams[].[logStreamName,lastIngestionTime]' --output json || echo 'Stream query failed'
done
echo 'Alarm transitions (UTC)'
aws cloudwatch describe-alarm-history --history-item-type StateUpdate --start-date "$(date -u -d '3 hours ago' +%FT%TZ)" --output json | jq -r --arg p "$p-" '.AlarmHistoryItems[] | select(.AlarmName|startswith($p)) | [.Timestamp,.AlarmName,.HistorySummary] | @tsv' || echo 'History unavailable'
remote=$(cat <<'REMOTE'
K=/usr/local/bin/kubectl
$K get nodes -L topology.kubernetes.io/zone
$K -n movienights get pods -o wide
$K -n monitoring get ds
$K -n monitoring get pods -o wide
echo 'Prometheus up by job and target'
$K get --raw '/api/v1/namespaces/monitoring/services/prometheus:9090/proxy/api/v1/query?query=up' | python3 -c 'import sys,json; rows=json.load(sys.stdin)["data"]["result"]; print("targets:",len(rows)); [print(r["metric"].get("job"),r["metric"].get("instance"),r["value"][1]) for r in rows]'
REMOTE
)
id=$(aws ssm send-command --instance-ids "$server" --document-name AWS-RunShellScript --parameters "$(jq -n --arg s "$remote" '{commands:[$s]}')" --query Command.CommandId --output text)
aws ssm wait command-executed --command-id "$id" --instance-id "$server" || true
aws ssm get-command-invocation --command-id "$id" --instance-id "$server" --output json | jq -r '.Status,.StandardOutputContent,.StandardErrorContent'
