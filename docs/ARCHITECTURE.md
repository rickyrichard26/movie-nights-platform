# Architecture - Movie nights (`ci-takahindangen-rick-2983`)

```mermaid
flowchart TB
  user([Users / k6]) -->|443 self-signed, 80 -> 443| alb
  subgraph VPC["VPC 10.15.0.0/16 (us-east-1)"]
    subgraph AZa["AZ a"]
      pa["public-a 10.15.0.0/24<br/>ALB node, NAT instance (EIP)"]
      aa["app-a 10.15.10.0/24<br/>k3s server .10 + agents (ASG)"]
      da["db-a 10.15.20.0/24<br/>MySQL PRIMARY .10 + EBS gp3"]
    end
    subgraph AZb["AZ b"]
      pb["public-b 10.15.1.0/24<br/>ALB node"]
      ab["app-b 10.15.11.0/24<br/>k3s agents (ASG)"]
      db["db-b 10.15.21.0/24<br/>MySQL REPLICA .10 + EBS gp3"]
    end
    alb{{ALB :80/:443 -> TG :30080 /readyz}}
    pa --- alb
    pb --- alb
    alb -->|SG alb->app 30080| aa
    alb --> ab
    aa -->|SG app->db 3306| da
    ab -->|3306| da
    da -. async GTID binlog .-> db
  end
  aa -->|NAT instance| internet((Internet: ECR, SSM, apt))
  aa --> s3[(S3 files bucket<br/>versioned, SSE, BPA, presigned 60 s)]
  da -->|mysqldump every 2h| s3b[(S3 backups bucket<br/>30-day lifecycle)]
  ecr[(ECR immutable tags, scan on push)] --> aa
  ssm[(SSM Parameter Store SecureString)] --> aa
  ssm --> da
  aa --> cw[CloudWatch Logs + alarms + dashboard]
  da --> cw
  cw --> sns[SNS email]
```

## Variant -> where it is applied
| Variant field | Value | Applied in |
|---|---|---|
| theme | Movie nights | `APP_NAME` (k8s ConfigMap), items = movie-night events |
| prefix | ci-takahindangen-rick-2983 | every resource `Name`, provider `default_tags` `Project`, S3/ECR/SSM/log-group names |
| vpc_cidr | 10.15.0.0/16 | `modules/network` - six /24 subnets via `cidrsubnet` |
| traffic_pattern | scheduled-peaks | ASG scheduled actions (Fri/Sat 17:30-23:30) + CPU target tracking; k6 peak profile |
| rpo | 4 h | DLM snapshots + mysqldump every `floor(rpo/2)` = 2 h; replica lag alarm |
| rto | 30 min | `scripts/drills/db-failover.sh`, `restore-test.sh` print elapsed vs 1800 s |
| budget | 15 USD | NAT instance, small nodes, S3 gateway endpoint; `aws_budgets_budget` (real account) / lab spend counter |
| db_engine | mysql 8.0 | `modules/database`, `app/sql/mysql_roles.sql` |
| clickhouse | no | not deployed, `CLICKHOUSE_URL` unset |
| cluster | k3s-on-autoscaled-vms | `modules/cluster`: 1 server + ASG agents (min 2, 2 AZ) |
| hpa target | 70 % | `k8s/30-hpa-pdb.yaml` |
| password policy | >= 16, symbol | `validate_password` (DB), `PASSWORD_MIN_LENGTH=16` (app), `random_password` + `tests/test_variant.py` (CI) |
| alert CPU / 5xx | 60 % / 5 per min | `modules/monitoring` alarms (+ Prometheus rule for 5xx) |
| backup retention | 30 d | DLM retain rule + S3 lifecycle on `mysql/` |

## Network rules (every SG / NACL rule, with reason)
| Layer | Rule | Why |
|---|---|---|
| sg-alb in | 0.0.0.0/0 tcp 80, 443 | only public entry point |
| sg-alb out | sg-app tcp 30080 | forward to Traefik NodePort |
| sg-app in | sg-alb tcp 30080 | ALB health + traffic only |
| sg-app in | sg-app all | k3s API 6443, flannel 8472/udp, kubelet 10250 between nodes |
| sg-app out | all | ECR/SSM/S3/apt through NAT (stateful, no inbound opened) |
| sg-db in | sg-app tcp 3306 | app tier only, by SG reference |
| sg-db in | sg-db tcp 3306 | primary <-> replica |
| sg-nat in | sg-app, sg-db all | NAT for private tiers only |
| NACL db in | app /24s 3306; db /24s 3306; VPC 1024-65535; 0.0.0.0/0 1024-65535 | stateless return traffic. The 0.0.0.0/0 ephemeral rule is only the reply path of NAT egress (SG still drops unsolicited traffic) - accepted, documented |
| NACL db out | 443, 80 (0.0.0.0/0), 53 (VPC), ephemeral to app/db /24s, 3306 to db /24s | updates, SSM/S3, DNS, replies, replication |
No rule allows `0.0.0.0/0` inbound except ALB 80/443. No SSH anywhere (no key pair, sshd disabled; SSM Session Manager).

## Well-Architected notes (fill with your evidence)
- **Operational excellence** - everything in Terraform; one `terraform.tfvars`; drills scripted; CI deploy + rollback; saved Logs Insights query follows `request_id`.
- **Security** - SG chaining + NACL, IMDSv2, no keys on hosts, secrets from SSM at deploy/boot (files 0400/0440), TLS on ALB, non-root read-only pods, gitleaks/Trivy/IaC scans.
- **Reliability** - 2 AZ ALB, ASG self-healing, HPA min 2 + PDB + zone spread, MySQL replica in the other AZ, backups every 2 h; known SPOFs: single k3s server, single NAT, manual DB failover (ADRs).
- **Performance efficiency** - HPA 70 %, node target tracking 50 %, scheduled pre-scaling before peaks, S3 presigned downloads bypass the app.
- **Cost optimization** - NAT instance, t3.small, S3 gateway endpoint, lifecycle tiering, run-in-windows + destroy (see COST.md).
- **Sustainability** - right-sized instances, scale-in after peaks, teardown after grading.
