# ---- Personal variant (no secrets here) ----
theme                 = "Movie nights"
prefix                = "ci-takahindangen-rick-2983"
vpc_cidr              = "10.15.0.0/16"
traffic_pattern       = "scheduled-peaks"
rpo_hours             = 4
rto_minutes           = 30
monthly_budget_usd    = 15
db_engine             = "mysql"
clickhouse_required   = false
cluster               = "k3s-on-autoscaled-vms"
hpa_cpu_target        = 70
password_min_length   = 16
password_req_symbol   = true
alert_cpu_pct         = 60
alert_5xx_per_min     = 5
backup_retention_days = 30

# ---- Environment ----
region      = "us-east-1"
alert_email = "CHANGE-ME@example.com"
