# Runbook (Learner Lab, AWS) - milestones M1-M7

## 0. One-time
1. Create your repo from the template, copy this tree in, set `APP_OWNER` (name + student ID) in `k8s/00-configmap.yaml` and `.env`.
2. Start the lab, copy the AWS CLI credentials (they expire every few hours; repeat when the session restarts).
3. Edit `terraform/terraform.tfvars` -> `alert_email` (confirm the SNS e-mail subscription afterwards). Variant values are already set.
4. `enable_dlm=false` if the lab blocks Data Lifecycle Manager (then run `scripts/ebs-snapshot-fallback.sh` from a timer).

## M1 local
`cp .env.example .env && docker compose --profile mysql up --build` (set the mysql `DB_URL` line), `make venv test lint`.

## M2-M4 platform
```bash
cd terraform && terraform init && terraform apply        # note the duration for the report
# push the first image (ECR repo exists after apply)
aws ecr get-login-password | docker login --username AWS --password-stdin <acct>.dkr.ecr.us-east-1.amazonaws.com
docker build -t <ecr_repo_url>:v1 . && docker push <ecr_repo_url>:v1
aws s3 sync k8s s3://<backup_bucket>/k8s
# on the k3s server via Session Manager (aws ssm start-session --target <k3s_server_instance_id>)
sudo /usr/local/bin/deploy-app.sh v1
curl -k https://$(terraform output -raw alb_dns_name)/info
```
Boot takes ~6-10 min (DB replica waits for the primary; agents wait for the server). Logs: `/var/log/bootstrap.log` or CloudWatch `/<prefix>/bootstrap`.

## M5 CI/CD
Add GitHub secrets `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` (refresh per lab session). Push to `main` -> ci runs lint/test/gitleaks/trivy/terraform/kubeconform/build/scan/push/deploy. Demonstrate rollback once: push a bad tag (e.g. break `/readyz`) -> deploy fails -> auto `rollout undo`; or run the `rollback` workflow.

## M6 monitoring + load test
`k6 run -e BASE=https://<alb> scripts/loadtest/k6-peak.js`; screenshot `kubectl get hpa -w`, ASG activity, dashboard `<prefix>-platform`. Fire the 5xx alarm: `sudo systemctl stop mysql` on the primary (SSM session) -> `/api/items` returns 500 and `/readyz` 503; send ~50 requests/min; alarm `5xx-above-5-per-min` fires. `sudo systemctl start mysql` -> OK mail. CPU alarm: k6 peak.
Request tracing: Logs Insights saved query `<prefix>/trace-request-id` (take the id from `curl -ki .../ | grep x-request-id`).

## M7 drills (record times)
| Drill | Command | Pass criterion |
|---|---|---|
| Pod kill | `kubectl -n movienights delete pod <one>` while `availability-probe.sh` runs | 0 failed probes |
| Node kill | terminate one agent EC2 | ALB keeps 200, ASG replaces node |
| Zone | `sudo scripts/drills/zone-failure.sh us-east-1b` (server in 1a) | pods on remaining nodes, site up |
| Rolling update | push new tag while probing | 0 failures |
| DB failover | `scripts/drills/db-failover.sh` | < 1800 s, data loss << 4 h |
| Restore | `sudo BACKUP_BUCKET=... scripts/drills/restore-test.sh` on a DB node | < 1800 s, rows present |
| DB security | `scripts/drills/db-security-test.sh` (needs `PREFIX`) on primary | weak passwords + ro/rw actions rejected |
| Evidence | `kubectl get nodes -L topology.kubernetes.io/zone`, `get pods -o wide`, `get hpa`, `rollout history`, `systemctl status k3s mysql`, `ss -tulpn`, snapshot list, presigned URL expiry (`curl` after 60 s -> 403) |

## Teardown
`terraform destroy`, then screenshot empty EC2/ELB/EBS/S3 lists. (Buckets are not `force_destroy`: empty versions first or add `force_destroy = true` if you want one-step teardown.)
