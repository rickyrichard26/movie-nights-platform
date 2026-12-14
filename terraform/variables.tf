variable "theme" { type = string }
variable "prefix" { type = string }
variable "vpc_cidr" { type = string }
variable "traffic_pattern" {
  type = string
  validation {
    condition     = contains(["steady", "spiky", "scheduled-peaks"], var.traffic_pattern)
    error_message = "traffic_pattern must be steady, spiky or scheduled-peaks."
  }
}
variable "rpo_hours" { type = number }
variable "rto_minutes" { type = number }
variable "monthly_budget_usd" { type = number }
variable "db_engine" {
  type = string
  validation {
    condition     = var.db_engine == "mysql"
    error_message = "This platform implements the mysql variant."
  }
}
variable "clickhouse_required" { type = bool }
variable "cluster" { type = string }
variable "hpa_cpu_target" { type = number }
variable "password_min_length" { type = number }
variable "password_req_symbol" { type = bool }
variable "alert_cpu_pct" { type = number }
variable "alert_5xx_per_min" { type = number }
variable "backup_retention_days" { type = number }

variable "region" {
  type    = string
  default = "us-east-1"
}
variable "alert_email" { type = string }
variable "instance_profile" {
  description = "Learner Lab: LabInstanceProfile (cannot create IAM). Real account: create the least-privilege role (docs/iam-least-privilege-policy.json)."
  type        = string
  default     = "LabInstanceProfile"
}
variable "iam_role_name" {
  type    = string
  default = "LabRole"
}
variable "nat_type" {
  description = "instance (cheap, ~$4/mo) or gateway (managed, ~$33/mo). See docs/adr/0001."
  type        = string
  default     = "instance"
}
variable "k3s_node_type" {
  type    = string
  default = "t3.small"
}
variable "db_node_type" {
  type    = string
  default = "t3.small"
}
variable "agents_min" {
  type    = number
  default = 2
}
variable "agents_max" {
  type    = number
  default = 4
}
variable "enable_dlm" {
  description = "EBS Data Lifecycle Manager. If the lab blocks it, set false and use the snapshot timer on the DB node."
  type        = bool
  default     = true
}
variable "enable_budget" {
  description = "AWS Budgets is blocked in Learner Lab; set true in a real account."
  type        = bool
  default     = false
}
variable "peak_timezone" {
  type    = string
  default = "Asia/Almaty"
}
