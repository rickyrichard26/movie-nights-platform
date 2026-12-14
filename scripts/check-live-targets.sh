#!/usr/bin/env bash
# Inspect the live scrape registry separately from the PromQL up time series.
set -euo pipefail
export AWS_REGION=us-east-1 AWS_PAGER=""
p=ci-takahindangen-rick-2983
s=i-0ba39554dc2832ffd
arn=$(aws sts get-caller-identity --query Arn --output text)
[[ "$arn" == arn:aws:sts::851725525180:assumed-role/voclabs/* ]] || exit 1
echo "$p $(date -u)"
echo "Running + pending instances in us-east-1 (lab limit 9)"
aws ec2 describe-instances --filters Name=instance-state-name,Values=running,pending --query 'length(Reservations[].Instances[])' --output text
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$p-agents" --query 'AutoScalingGroups[0].{Desired:DesiredCapacity,Max:MaxSize,Workers:Instances[].HealthStatus}' --output json
for m in GroupDesiredCapacity GroupInServiceInstances; do
  echo "$m latest 3 samples"
  aws cloudwatch get-metric-statistics --namespace AWS/AutoScaling --metric-name "$m" --dimensions Name=AutoScalingGroupName,Value="$p-agents" --period 60 --statistics Average --start-time "$(date -u -d '15 min ago' +%FT%TZ)" --end-time "$(date -u +%FT%TZ)" --query 'reverse(sort_by(Datapoints,&Timestamp))[:3].[Timestamp,Average]' --output json
done
remote=$(cat <<'END'
set -e
K=/usr/local/bin/kubectl
$K -n movienights get pods -o wide
$K -n movienights get hpa
$K -n monitoring get ds
$K get --raw '/api/v1/namespaces/monitoring/services/prometheus:9090/proxy/api/v1/targets?state=active' | python3 -c 'import json,sys
t=json.load(sys.stdin)["data"]["activeTargets"]
print("Active targets:",len(t))
for a in t:
 print(a["labels"].get("job"),a["labels"].get("instance"),a["health"],a["lastScrape"])'
END
)
id=$(aws ssm send-command --instance-ids "$s" --document-name AWS-RunShellScript --parameters "$(jq -n --arg s "$remote" '{commands:[$s]}')" --query Command.CommandId --output text)
aws ssm wait command-executed --command-id "$id" --instance-id "$s" || true
aws ssm get-command-invocation --command-id "$id" --instance-id "$s" --output json | jq -r '.Status,.StandardOutputContent,.StandardErrorContent'
