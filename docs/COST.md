# Cost (us-east-1, on-demand list prices - verify in the AWS Pricing Calculator and attach the screenshot)
| Item | Qty | ~USD/hour |
|---|---|---|
| t3.small (k3s server + 2 agents + 2 DB) | 5 x 0.0208 | 0.104 |
| t3.nano NAT instance | 1 x 0.0052 | 0.005 |
| ALB (+ LCU, light) | 1 | ~0.030 |
| Public IPv4 (ALB x2, NAT EIP) | 3 x 0.005 | 0.015 |
| EBS gp3 ~112 GB (92 root + 20 data) | 0.08/GB-mo | ~0.012 |
| **Total** | | **~0.17/h = ~122 USD for a 24/7 month** |

The cap is **15 USD**, so the platform is *not* run 24/7: ~85-90 running hours total. Plan: build, collect evidence in 2-3 windows (~8-10 h each), `terraform destroy` between them. Peaks scale agents to 3-4 nodes (+0.02/h each).
Optimizations applied / planned: (1) NAT instance instead of gateway (-28 USD/mo), (2) S3 gateway endpoint, (3) t3.small everywhere + `db_node_type=t3.micro` option, (4) scheduled scale-in after peaks, (5) S3 lifecycle tiering + 30-day expiry of dumps, (6) destroy when idle. Budget alert: `enable_budget=true` in a real account (80 % actual, 100 % forecast); in Learner Lab screenshot the lab spend counter.
