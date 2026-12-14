# CSS4005 Final Project Report - Movie nights
Student: Rick Takahindangen (STUDENT_ID)   Track: AWS Learner Lab (us-east-1)   Repo: <public GitHub URL>

## 0. Variant table
| Field | Value | Where applied / evidence |
|---|---|---|
| theme | Movie nights | `APP_NAME`; screenshot of `/` |
| resource prefix | ci-takahindangen-rick-2983 | resource names + `Project` tag (console screenshot) |
| VPC CIDR | 10.15.0.0/16 | `modules/network`, route tables |
| traffic pattern | scheduled-peaks | ASG scheduled actions + target tracking; k6 graphs |
| RPO | 4 h | snapshots + dumps every 2 h; snapshot list |
| RTO | 30 min | restore + failover timings |
| budget | 15 USD | spend counter screenshot |
| DB engine | mysql | primary + replica; `SHOW REPLICA STATUS` |
| ClickHouse | no | not deployed |
| cluster | k3s-on-autoscaled-vms | `kubectl get nodes -L topology.kubernetes.io/zone` |
| HPA CPU | 70 % | `kubectl get hpa` |
| password policy | >= 16, symbol | rejected weak password; `tests/test_variant.py`; `/api/admin/check-password` |
| alerts | CPU > 60 %, 5xx > 5/min | alarm firing + resolved e-mails |
| retention | 30 days | DLM policy + S3 lifecycle JSON |

## 1. Architecture and shared responsibility  -> docs/ARCHITECTURE.md (diagram, CIDRs, rule table)
## 2. Networking evidence (5.1)  -> route tables, SG table, DB port test from internet/public tier (timeouts)
## 3. Compute and Linux (5.2)  -> launch template, `scripts/*.sh`, `systemctl status`, `ss -tulpn`
## 4. Storage (5.3)  -> bucket settings, lifecycle JSON, presigned URL working then 403 after 60 s, snapshots
## 5. Kubernetes (5.4) and LB/scaling (5.5)  -> outputs listed in the assignment, load-test graphs, self-healing demo
## 6. Database (5.6)  -> roles + denied actions, weak password rejected, backups, restore time, failover time
### Self-hosted vs RDS/Aurora (write your own analysis; points to cover)
| | Self-hosted (this project) | Amazon RDS MySQL |
|---|---|---|
| Backups | own DLM + mysqldump scripts, you test restores | automated backups + PITR |
| Patching | unattended-upgrades + manual major versions | managed maintenance windows |
| Failover | manual script (measured X s) | Multi-AZ automatic, ~1-2 min |
| Cost | 2 x t3.small + EBS (~30 USD/mo) | ~2-3x for equivalent Multi-AZ |
| Effort | high; full control, learning value | low; less tuning freedom |
Choose self-hosted for learning/cost control or unsupported extensions; RDS for production teams without a DBA.
## 7. IAM and secrets (5.7)
IAM gap (Learner Lab): instances use `LabInstanceProfile`/`LabRole`; the least-privilege policy I would attach is `docs/iam-least-privilege-policy.json`. Secrets: SSM SecureString fallback (ADR 0005). Rotation plan in ADR 0005 (+ do it once as stretch).
## 8. CI/CD (5.9) - credentials: lab session credentials in GitHub Secrets (OIDC needs IAM roles the lab forbids)
## 9. Security findings table
| Finding | Severity | Status | Why |
|---|---|---|---|
| LabRole is broader than least privilege | High | Accepted | Lab cannot create IAM roles; policy JSON provided |
| k3s runs as root | Medium | Accepted | kubelet requirement; pods are non-root/read-only |
| NACL allows 1024-65535 from 0.0.0.0/0 on DB subnets | Low | Accepted | stateless return path for NAT egress; SG blocks unsolicited |
| Self-signed TLS | Medium | Accepted | no domain (ADR 0004) |
| IMDS hop limit 2 on k3s nodes | Low | Accepted | pods need the instance role (boto3); IMDSv2 required |
| Secrets in Terraform state | Medium | Mitigated | git-ignored local state / encrypted S3 backend |
| Add gitleaks / Trivy / pip-audit results from CI here | | | |
## 10. Monitoring and logging (5.12)  -> dashboard screenshot, 6 alarms, alarm firing + resolving, Logs Insights request_id trace
## 11. HA drills (5.13) - tables from RUNBOOK M7
## 12. Cost - docs/COST.md + Pricing Calculator screenshot + actual spend
## 13. Well-Architected review - docs/ARCHITECTURE.md, expand each pillar with your screenshots
## 14. ADRs - docs/adr/0001-0005
## 15. References / AI assistance - k3s docs, Terraform AWS provider docs, MySQL 8.0 replication docs; this scaffold was drafted with an AI assistant and must be understood and verified by you.
