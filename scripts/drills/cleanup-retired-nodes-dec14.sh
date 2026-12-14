#!/usr/bin/env bash
# One-time cleanup approved for three terminated CSS4005 workers only.
set -euo pipefail
export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_PAGER=""
p=ci-takahindangen-rick-2983
server=i-0ba39554dc2832ffd
old=(i-0814d0d06658fb5bf i-0c57c0cb4942b385f i-0ca1873111eb2e813)
trap 'echo "Stopped. Check the guard or AWS error above." >&2' ERR
arn=$(aws sts get-caller-identity --query Arn --output text)
[[ $arn == arn:aws:sts::851725525180:assumed-role/voclabs/* ]]
asg=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$p-agents" --query 'AutoScalingGroups[0].Instances' --output json)
jq -e '[.[] | select(.HealthStatus=="Healthy" and .LifecycleState=="InService") | .AvailabilityZone] | unique | length >= 2' <<<"$asg" >/dev/null
for id in "${old[@]}"; do
  jq -e --arg i "$id" 'all(.[]; .InstanceId != $i)' <<<"$asg" >/dev/null
  count=$(aws ec2 describe-instances --filters "Name=instance-id,Values=$id" --query 'length(Reservations[].Instances[] | [?State.Name!=`terminated`])' --output json)
  [[ $count == 0 ]]
  echo "$id: no live EC2 or ASG member"
done
remote=$(cat <<'REMOTE'
#!/bin/bash
set -euo pipefail
K=/usr/local/bin/kubectl
p=ci-takahindangen-rick-2983
[[ $($K get node "$p-i-0ba39554dc2832ffd" -o name) == node/* ]]
[[ $($K -n movienights get deployment movie-nights -o jsonpath='{.status.availableReplicas}') -ge 2 ]]
check() {
  local ready
  ready=$($K get node "$1" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}') || return 1
  [[ $ready == False || $ready == Unknown ]]
}
targets=()
for id in i-0814d0d06658fb5bf i-0c57c0cb4942b385f i-0ca1873111eb2e813; do
  node="$p-$id"
  present=$($K get node "$node" --ignore-not-found -o name)
  if [[ -z $present ]]; then echo "Already absent: $node"; continue; fi
  check "$node" || { echo "Refusing: $node"; exit 1; }
  targets+=("$node")
done
for node in "${targets[@]}"; do
  check "$node" || exit 1
  $K delete node "$node" --wait=false
done
$K get nodes -L topology.kubernetes.io/zone
$K -n movienights get deployment movie-nights
REMOTE
)
id=$(aws ssm send-command --instance-ids "$server" --document-name AWS-RunShellScript --parameters "$(jq -n --arg s "$remote" '{commands:[$s]}')" --query Command.CommandId --output text)
echo "SSM: $id"
aws ssm wait command-executed --command-id "$id" --instance-id "$server" || true
aws ssm get-command-invocation --command-id "$id" --instance-id "$server" --output json | jq -r '.Status,.StandardOutputContent,.StandardErrorContent'
