# Movie nights - production-grade platform on AWS (CSS4005 final project)

FastAPI app (movie-night events + poster attachments) running on **k3s over an autoscaled VM fleet in 2 AZs**, behind an **ALB (HTTPS)**, with a **self-hosted MySQL 8.0 primary + replica**, S3 attachments via presigned URLs, secrets in SSM, everything in **Terraform**, deployed by **GitHub Actions**, observed with **CloudWatch + Prometheus + Fluent Bit**.
Prefix `ci-takahindangen-rick-2983` | VPC `10.15.0.0/16` | HPA 70 % | alarms CPU > 60 %, 5xx > 5/min | RPO 4 h / RTO 30 min | retention 30 d. Details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

```
app/ tests/ Dockerfile compose.yaml     the service (template, + presigned download, SigV4)
terraform/                              modules: network storage secrets database alb cluster monitoring; terraform.tfvars = variant
scripts/                                VM bootstrap (lib-common, k3s-*, db-bootstrap, nat), deploy-app, backups, drills/, loadtest/
k8s/                                    app manifests (+ monitoring/: Prometheus, kube-state-metrics, Fluent Bit)
.github/workflows/                      ci.yml (lint-test-scan-build-push-deploy-rollback), rollback.yml
docs/                                   ARCHITECTURE, ADRs, RUNBOOK, COST, REPORT draft, IAM policy
```
Deploy: see [docs/RUNBOOK.md](docs/RUNBOOK.md). **Cost warning:** ~0.17 USD/h; never leave it running - `terraform destroy` after collecting evidence.
Before first apply: set `alert_email`, `APP_OWNER` (name + ID); Learner Lab credentials expire - re-run `terraform apply` after a restart.
Local dev: `cp .env.example .env && docker compose up --build`.
