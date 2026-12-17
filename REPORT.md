# Movie nights | CSS4005

## 0. Cover

CSS4005 Final Project Report

**Movie nights** Ricky Richard Takahindangen  /  Student ID 78831

**Course and stream** CSS4005-ENG-1

**Track and region** AWS Academy Learner Lab, us-east-1. Zones us-east-1a and us-east-1b.

**Public repository** https://github.com/rickyrichard26/movie-nights-platform

**Submission and accompanying video** 17 December 2026. Movie-Nights-Voiceover.mp4 accompanies the report. This narrated walkthrough uses saved screenshots and CloudShell results.

**Evidence still required** On 14 December the application served requests. On 17 December five HTTPS routes returned 200 after temporary registration of the k3s server. Worker redundancy remains unverified. Remaining work includes failover, load tests and notification evidence, a passing pipeline, cost evidence and a recorded demo if the platform is torn down.

## 1. Variant applied

Movie nights on AWS Academy

The submitted PDF includes the complete individual table. See [the applied configuration](terraform/terraform.tfvars) for the deployment values.

**Student** Ricky Richard Takahindangen. Student ID 78831.

**Version** The deployed image uses tag 5bb2d8827546. See terraform/terraform.tfvars for personal values. Lab overrides disable DLM and cap worker count at three.

## 2. Architecture

[Deployment diagram](docs/ARCHITECTURE.md)

The request path spans two zones.

**Request path** HTTPS reaches an Application Load Balancer (ALB). The ALB forwards HTTP to port 30080 on k3s workers. Traefik routes / to the movie-nights Service on port 80 and then to FastAPI on port 8000.

**Data path** The application writes event metadata to MySQL in zone A. The primary streams binary logs to zone B. Attachments use a private S3 bucket, while logical dumps and manifests use a separate bucket.

**Shared responsibility** AWS operates the physical network and managed service infrastructure. The operator maintains guest systems, k3s, MySQL, backups, application releases, access controls and validation of restores.

**Decision 1. Use k3s on EC2** The personal variant requires autoscaled VMs. k3s fits small instances, but a single control plane limits recovery during a zone outage.

**Decision 2. Separate database hosts** A primary and replica on separate VMs keep data outside pod lifecycles. Promotion and patching require operator intervention.

**Decision 3. Use an S3 gateway endpoint** S3 traffic can avoid the NAT instance. General outbound connectivity still depends on the NAT in zone A.

**Decision 4. Use immutable image tags** A commit-derived tag identifies each release. A rollback needs a retained image and a tested procedure. The design diagram is in docs/ARCHITECTURE.md.

## 3. Networking

Six subnets isolate application and data traffic.

**Public tier** 10.15.0.0/24 and 10.15.1.0/24 host the public load balancer. The NAT instance was observed at 10.15.0.100. The VPC is [project VPC].

**Application tier** 10.15.10.0/24 and 10.15.11.0/24 hold the k3s nodes. The control plane uses 10.15.10.10. The ALB sends traffic to Traefik on TCP 30080.

**Database tier** 10.15.20.0/24 and 10.15.21.0/24 hold the primary and replica. The intended security groups allow MySQL on TCP 3306 from the application group and the database peer group.

**TLS evidence** Chrome reported NET::ERR_CERT_AUTHORITY_INVALID on the ALB hostname. Its certificate fingerprint matched the Terraform public certificate. Curl used the certificate as a trust anchor with the matching lab hostname and connected to the ALB. All four routes returned HTTP 200. Public browser trust remains unresolved.

**Evidence limits** EC2 inventory confirmed the two zones. A full route and security group export and HTTP redirect evidence remain outstanding. See terraform/modules/network/main.tf and terraform/modules/alb/main.tf.

## 4. Compute, Linux and the Kubernetes cluster

Three k3s nodes reached Ready.

**EC2 inventory** CloudShell showed six running instances in the project VPC. Five t3.small instances hosted one server, two workers and two database nodes. A t3.nano handled NAT.

**Operating system** Systems Manager reported the k3s server and both database machines Online on Ubuntu 24.04. The server reported cloud-init done and k3s active.

**Cluster evidence** kubectl get nodes showed v1.31.4+k3s1. The control plane and one worker were in us-east-1a. The other worker was in us-east-1b. CoreDNS, metrics-server and two Traefik pods were Running.

**Application placement** At 13:56 UTC, pod zvflv ran on worker [instance ID omitted] in us-east-1a and pod v76ch on [instance ID omitted] in us-east-1b. Each was 1/1 Running with zero restarts. Both workers were Healthy and InService. The ALB reported both healthy.

**Worker replacement** ASG history confirmed termination of three workers after ELB health check failures at 12:58:55, 13:07:03 and 13:13:00 UTC. All three stale Node objects were removed after verifying EC2 and ASG membership. At 14:03 UTC, all three remaining nodes were Ready. A controlled zone failure and a rolling update still require separate tests.

## 5. Load balancing and auto scaling

Two targets passed load balancer health checks.

**Observed** The target group reported two healthy instances. Kubernetes exposed ClusterIP 10.43.126.72 on port 80 and an Ingress using Traefik. The ALB checks /readyz.

**Pod scaling** The HPA showed CPU 4% against the personal target of 70%, with two current replicas, minimum two and maximum eight. This is one sample under light load.

**Node scaling** The saved plan used minimum two, desired two and maximum three workers. With two existing CSS4003 instances, maximum planned usage reaches the lab limit of nine. There is no spare instance at that peak.

**Peak schedule** The worker schedule raises desired capacity to three on Friday and Saturday at 17:30 Asia/Almaty and returns it to two at 23:30. Configuration alone cannot establish that either action ran.

**Pending evidence** Record request rate, errors, p95 latency, pod and node counts during scale-out and recovery. Resolve stale node records before a failure drill. See terraform/modules/cluster/main.tf.

## 6. Storage

The application stored a 97-byte ticket in S3.

**Application upload** POST /api/items/1/attachment returned attachment_name movie-night-ticket.txt for Interstellar Movie Night. The uploaded file was a text ticket. A poster upload has not been tested.

**S3 listing** At 2026-12-14 13:25:14 the files bucket listed 97 bytes at items/1/[object key omitted]. This matches the key structure generated by app/main.py.

**Bucket controls** The files bucket reported versioning Enabled and default encryption AES256. BlockPublicAcls, IgnorePublicAcls, BlockPublicPolicy and RestrictPublicBuckets were all true. These observations apply to the files bucket.

**Download integrity** GET /api/items/1/attachment returned HTTP 200 after following redirects over HTTPS. Both files had identical SHA-256 digests and cmp confirmed byte equality. Digest (hex, continued on the next line)

**SHA-256** d0c551780070e0bbdd3efea1a872c06fcff446f90254cc3e5e11f1e1ada1ea03

**Backups** A manual start of mysql-backup.service returned Result=success and ExecMainStatus=0. S3 listed one 1,011-byte SQL gzip archive at 13:35:05 UTC on 14 December 2026. The mysql-dumps-retention rule was Enabled with 30-day expiration. The timer showed 14:15 UTC as its next run. Scheduled execution and EBS snapshots still need verification.

**Isolated restore** The CloudShell drill imported the S3 dump into a separate MySQL container. Download, import and validation took 4 seconds. Including setup, the drill took 134 seconds. Row 1 matched Interstellar Movie Night, movie-night-ticket.txt. After a CLI flag correction, the test container exited with code 0. Its volume was retained.

## 7. Self-hosted database

The replica returned the event created by the API.

**MySQL 8.0.46** Server 1 was writable. Server 2 was read-only. Both reported GTID mode ON. The primary listener was corrected from loopback only to 127.0.0.1 and 10.15.20.10. The replica then finished bootstrap.

**Data evidence** POST /api/items created Interstellar Movie Night, ID 1. A SELECT on movienights.items on the replica returned the same title and creation time, 2026-12-14 13:23:17. Both threads reported Yes. Lag was zero seconds at that instant.

**Recovery limits** The screenshot confirms replication for one record. Data loss under failure and recovery time have not been measured against the four-hour RPO and 30-minute RTO.

**Managed alternative** With EC2 the operator handles patching, backups, replication, monitoring and promotion. RDS automates more of these tasks with managed backups and optional Multi-AZ failover. A price comparison remains open.

## 8. Identity and secrets

The lab uses a shared instance profile.

**Identity path** The lab account exposed LabRole and LabInstanceProfile. Terraform attaches the profile to nodes. The deployment script reads the database password and application secret from Parameter Store and mounts secret files for the application.

**Application isolation** The deployment specifies UID and GID 10001, a read-only root filesystem and a secret volume with mode 0440. The workload uses app_rw. Backup and replication have separate database identities.

**Production design** Use distinct permissions for application storage, image pulls, backup writes and deployment. Scope object access to the required bucket prefix and parameter access to the specific service. See docs/iam-least-privilege-policy.json.

**Rotation plan** Provision a second application account with the same required grants, update the secret reference, roll pods, check reads and writes, then retire the old account after approval. This procedure has not been demonstrated.

**To verify** Collect redacted policy evidence, database permission denials and password policy tests. Keep Terraform state, private keys, signed URLs and local Docker credentials out of the submission.

## 9. Containers and CI/CD

Image 5bb2d8827546 reached the browser.

**Build and registry** The multi-stage Python 3.12 image runs as UID 10001. Docker reported 329 MB locally. ECR reported an immutable repository and 117,399,670 bytes for tag 5bb2d8827546. Eight YAML files were uploaded to S3.

**Manual deployment** The application used MySQL and S3 with analytics disabled. The browser displayed the student identity and image tag. The API and browser returned different pod names for the same version.

**Pipeline status** GitHub Actions run 49281835604 passed tests, manifests and Terraform. Trivy configuration failed. Build and deployment were skipped in that run. CloudShell and Systems Manager delivered the observed release. A successful automated release and rollback remain outstanding.

**Test evidence** In the lab, 15 Python tests passed with three warnings. Kubeconform checked 24 resources. Fourteen shell scripts passed syntax checks.

## 10. Security checks

Findings and remaining verification

**Secret scanning  /  Passed step** Gitleaks succeeded in run 49281835604. This result applies to the tested revision.

**Image scanning  /  Pending** The ECR push succeeded. Registry and Trivy image results have not been captured.

**Infrastructure scan  /  Open** Trivy configuration exited with code 1. Run 49281835604 reported three critical and nine high findings. See the review on the next page. The dependency audit was skipped.

**Password policy  /  Partial** The configured minimum is 16 characters including a symbol. Database-level rejection evidence is pending.

**Network and IAM  /  Partial** The primary listens on loopback and its private IP. A review of all effective rules and service permissions is outstanding.

**Storage  /  Verified for files** Versioning, AES256 default encryption and all four public access blocks were observed on the files bucket. Backup bucket verification remains open.

**TLS  /  Lab limitation** The self-signed certificate worked with explicit trust for the lab name. Chrome did not trust the public endpoint. Use a certificate matching a controlled DNS name for public service.

### 10.1 Security review

The release gate caught 12 findings.

**Trivy config  /  GitHub Actions 49281835604** The following results describe the 14 December scan. The fixes are on fix/learner-lab-existing-buckets through 9b9959f. No repeat scan or AWS rollout is claimed.

**AWS-0104  /  3 critical** The application, database and NAT groups permitted all outbound protocols to any IPv4 address. Commit 57c9d92 limits external traffic to TCP 80 and 443 and adds group references for cluster and MySQL traffic. Internet destinations remain broad. Test package downloads, ECR pulls, SSM, replication and pod networking before adoption.

**KSV-0014 and KSV-0118  /  5 high** Prometheus, kube-state-metrics and Fluent Bit lacked read-only roots. Fluent Bit also lacked explicit privilege controls at two levels. Commits 27e01cc and acbd799 restrict these containers. Verify UID 10001 can read host logs and that Fluent Bit can still deliver a new event.

**KSV-0109  /  1 high** The scanner matched PASSWORD_MIN_LENGTH. The value 16 is a policy threshold. Commits a82cee5 and 9b9959f move the value to the application environment. DB_PASSWORD_FILE remains separate.

**AWS-0053, AWS-0095 and AWS-0132  /  3 high** The public ALB is the intended entry point. Review allowed clients and TLS. The SNS topic lacks explicit encryption. S3 uses AES256 rather than a customer-managed key. Before changing keys, check publisher permissions, lab limits and cost.

**CI controls** Commit e03e44a separates the dependency audit from the configuration scan and includes monitoring YAML in validation. Both jobs must pass before build. Commit 6ad7e07 requires a manual release on main for AWS deployment.

## 11. Infrastructure as Code

A partial apply required two repairs.

**Configuration** Terraform 1.9.8 ran in CloudShell. Modules cover network, storage, secrets, database, ALB, cluster and monitoring. The configuration passed fmt and validate. The initial saved plan had 118 additions.

**Learner Lab changes** Disabling DLM reduced the plan to 117 additions. The worker maximum was lowered to three for regional capacity. Neither change modified a personal variant value.

**Partial apply** EC2 rejected an unsupported character in a rule description. An organization policy denied S3 Object Lock reads. Both physical buckets already existed. Terraform state listed 94 entries, including data sources.

**Recovery** Commit 4189d34 removed tracking of the bucket objects with destroy disabled. Terraform still manages their configuration. The recovery apply reported 27 added, zero changed and zero destroyed. The buckets need separate handling during teardown and a fresh rebuild.

**State and reproducibility** The deployment used local state. Keep a restricted backup outside Git. Verify the backup before any teardown. A timed rebuild is outstanding. Bootstrap changes can cause database replacement and need plan review.

## 12. Monitoring and logging

The target alarm cleared after 20 minutes.

**CloudWatch alarm history  /  14 December 2026 UTC** The unhealthy-targets alarm went from OK to ALARM at 12:55:53 and from ALARM to OK at 13:15:53. This interval measures alarm state duration. User-facing downtime was not measured. Delivery of the two SNS emails remains unconfirmed.

**Auto Scaling activity** ELB health checks triggered three worker replacements. At 13:56:19 both current workers were healthy. The history documents automated replacement during deployment. A controlled zone outage was not performed.

**Prometheus target health** The up query returned 1 for both active application targets (10.42.6.2:8000 and 10.42.7.3:8000) and kube-state-metrics. The fourth target, 10.42.4.3:8000, returned 0. It belonged to the terminating pod on a retired worker.

**Log delivery** CloudWatch reported ingestion timestamps for three app streams, both database error streams and both bootstrap streams. The app and MySQL groups retain events for 14 days and bootstrap for seven. A request ID trace remains outstanding.

**Collector coverage** After cleanup, Fluent Bit improved from 3 of 6 to 3 of 3 Ready. At 14:03:50 UTC both application pods were Running with zero restarts. The old target still appeared in the up query. Check the active target registry separately.

**Scaling and alerts** HPA showed 5% CPU against a 70% target at two replicas. All seven alarms were OK at the inventory check. Six treat missing data as non-breaching. The worker CPU and target HTTP 5xx thresholds are 60% and five per minute.

**Evidence** CloudShell output from scripts/check-lab-monitoring.sh at c362c8e. The submitted PDF includes dashboard captures. Commit ba7ead5 enables the two ASG capacity metrics in code. AWS confirmed one-minute collection for both metrics. On 17 December the metrics showed two desired and zero in service.

### 12.1 Incident analysis

The public route lost all of its workers.

**14 December, 14:03 UTC** Two workers were healthy across the two zones. Both ALB targets were healthy. Three nodes were Ready and the application had two running pods.

**14 December, 17:18 UTC** After the lab restarted, the group had zero workers despite desired capacity two. The target list was empty. The ALB readiness request returned HTTP 503. The request skipped certificate verification and establishes only the HTTP response.

**17 December, 16:27 UTC** The CloudShell check at 802eab2 found four project VMs running, no suspended ASG processes, four NotReady worker records and one Ready server. At 16:24, 16:25 and 16:26 UTC GroupDesiredCapacity was 2 and GroupInServiceInstances was 0.

**Why pod status was insufficient** Only 10.42.0.25 on the server answered the Prometheus scrape. Three other application endpoints were down. Fluent Bit had one of five desired instances ready. The load balancer had no registered target. The subsequent recovery check is documented below.

**Diagnosis** The latest visible launches on 16 December at 18:27 UTC were cancelled with Client.InternalError. The message does not isolate a quota, key, template or permission failure. The two snapshots cannot establish a continuous outage duration.

**Recovery criteria** Inspect new scaling activity and termination reasons before authorizing changes. Require two Ready workers across zones, two healthy targets, verified HTTPS responses and an event read. Alert on actual capacity below desired even when the target list is empty.

### 12.2 Service recovery

One healthy target restored public access.

**Internal route  /  17 December 2026** The movienights Service listed only 10.42.0.25:8000. The pod ending in 7cdts ran on the k3s server. Another pod was Pending and three were Terminating. The four worker records were NotReady.

**Dependency checks** An SSM command on the server requested http://10.15.10.10:30080/readyz. Traefik returned HTTP 200 with ready, db and storage all true. The internal /info response identified release 5bb2d8827546, MySQL, S3 and the correct owner.

**Temporary routing change** CloudShell registered [instance ID omitted] on port 30080 in ci-takahindangen-rick-2983-tg. The operator checked the VPC and target group ARN before registration. The target health query returned healthy for this server alone.

**HTTPS verification through the ALB** Curl trusted the Terraform public certificate, used the matching lab hostname and connected to the ALB DNS address. Each request had a ten-second timeout. The test captured status codes only.

**Results from CloudShell** GET / returned 200. GET /healthz returned 200. GET /readyz returned 200. GET /info returned 200. GET /api/items returned 200. A second GET returned item 1, Interstellar Movie Night, created 2026-12-14T13:23:17 with attachment name movie-night-ticket.txt. Both readiness checks passed. The file bytes were last verified on 14 December.

**Remaining exposure** The single server combines application and control-plane duties. This manual registration is outside the worker group. No two-zone recovery, automatic failover or elapsed recovery time was established. Browser trust is unchanged.

**Exit plan** First verify healthy worker targets in both zones and application endpoints on those nodes. After approval, remove only the manual server registration, repeat the HTTPS checks and verify the event content. Preserve the state and evidence.

## 13. High availability, Well-Architected and cost

The operating window must fit USD 15.

**Operational excellence** The deployment could be recovered from a partial apply, but two manual repairs show why automated checks and a tested rebuild matter.

**Security** The files bucket blocks public access. Replace the lab certificate and review shared-role permissions before wider use.

**Reliability** Two targets were healthy and the replica contained event 1. Single NAT and control-plane dependencies remain. No measured zone or primary failure result is available.

**Performance efficiency** HPA utilization was 4% at one observation. Load tests must establish how quickly the service adds replicas and whether latency remains acceptable.

**Cost optimization** Use scheduled scale-in, an S3 gateway endpoint and short operating windows. At the earlier rough baseline of USD 0.1592/hour, 730 hours would cost about USD 116.22 before variable charges. A calculator export is still required.

**Sustainability** Scale down after peak demand and remove approved idle resources after evidence capture. Check retained snapshots and bucket versions separately.

**Accounting** Learner Lab displayed USD 15.10 of USD 50 across projects, up USD 8.80 from the earlier reading. Neither figure isolates CSS4005. Actual CSS4005 spend, budget-alert evidence and teardown proof are outstanding.

## 14. Reflection

A running process did not guarantee replication.

**Incident** The MySQL service was active on both hosts while the replica had zero channels and had logged 30 waits. Reading the effective bind address revealed that the primary accepted only local connections.

**Resolution** The repair script backed up both configuration files, removed the duplicate listener setting and validated the new configuration before restarting the primary. The next check showed both replication threads running. Reading event 1 on the replica tested actual data movement.

**Next iteration** Add a bootstrap timeout, check effective listener settings and require an application-level write and replica read before marking the database tier ready. Test recovery separately from steady-state replication.

**Evidence and sources** The results come from the student's AWS Academy CloudShell transcripts, browser captures and project code. See scripts/repair-primary-bind.sh at bb01b8b, scripts/db-bootstrap.sh at f9332db, and the deployment manifests. The repair commits are separate from the application image tag.

**Tools and AI assistance** Terraform, AWS CLI, Docker, kubectl, MySQL, GitHub Actions and curl were used. ChatGPT assisted with code changes, interpreting command output and drafting these documents. The student ran the deployment commands in CloudShell. The accompanying video uses synthetic narration. 

