# Movie Nights • CSS4005

Movie Nights is a FastAPI service for scheduling screenings and attaching tickets. The implementation uses Terraform, k3s on EC2, self-hosted MySQL and private S3 storage in us-east-1.

[Project report](REPORT.md) · [Architecture and decisions](docs/ARCHITECTURE.md) · [Operations](docs/RUNBOOK.md) · [CI runs](https://github.com/rickyrichard26/movie-nights-platform/actions)

## Deployment evidence

On 14 December 2026 two workers served traffic across two availability zones. Event 1 reached the MySQL replica. The downloaded ticket matched its original SHA-256 digest. A separate MySQL container restored the backup in 134 seconds including setup.

On 17 December the worker group had zero instances in service. Registering the existing k3s server temporarily restored the public path. Five HTTPS routes returned 200 and the API returned event 1 again. This is a historical snapshot. Two-zone recovery, a complete failover drill and the USD 15 project cost ceiling remain unverified.

```mermaid
flowchart TD
 Client -->|HTTPS| ALB
 ALB -->|30080| A[Worker in zone A]
 ALB -->|30080| B[Worker in zone B]
 ALB -. temporary route .-> C[k3s server]
 A --> App[Traefik and FastAPI]
 B --> App
 C --> App
 App --> DB[MySQL primary]
 DB -->|GTID replication| Replica[MySQL replica]
 App --> Files[Private S3 attachments]
 DB --> Backups[S3 logical backups]
```

## Reproduce and review

1. For local development, copy `.env.example` to `.env`, supply local credentials and run `docker compose up --build`. Keep secrets and state out of Git.
2. For the lab, verify the account, region, project prefix, budget and active Terraform state in CloudShell. Review [the storage module](terraform/modules/storage/main.tf) first. This recovery branch expects the two project buckets to exist. On a fresh account provision and verify ownership of those buckets separately before planning.
3. Run `terraform -chdir=terraform init`, `terraform -chdir=terraform fmt -check -recursive` and `terraform -chdir=terraform validate`. Supply alert_email privately. The lab deployment used enable_dlm=false and agents_max=3. Inspect every plan for replacements, especially database instances after bootstrap changes. Require approval before applying.
4. Review [the deployment scripts](scripts/) and [manifests](k8s/). The observed release used CloudShell, ECR and Systems Manager. The workflow checks pull requests and main pushes. Publishing to ECR and deploying require a manual CI dispatch on main with deploy_to_lab selected, current authorized credentials and passing checks.
5. Verify worker membership, target health, HTTPS readiness, the event list, replication and backup integrity. Before any approved cleanup, inventory versioned bucket contents and independently managed resources. Do not reset the shared lab.

## Lessons from the deployment

A running MySQL service still rejected remote connections because of its effective listener. A running application pod also continued to answer internal checks while the ALB had no targets. Verify the full request path and read back data before declaring recovery.

The historical Trivy configuration scan blocked CI. Changes in this repository require fresh validation. See the report for the findings, limits of the evidence and the distinction between a data restore and full service recovery.
