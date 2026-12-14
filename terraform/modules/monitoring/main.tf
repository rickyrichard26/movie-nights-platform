resource "aws_sns_topic" "alerts" {
  name = "${var.prefix}-alerts"
}
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

locals {
  alarm_actions = [aws_sns_topic.alerts.arn]
}

# 1) CPU above the variant threshold (k3s agents ASG average)
resource "aws_cloudwatch_metric_alarm" "cpu" {
  alarm_name          = "${var.prefix}-cpu-above-${var.alert_cpu_pct}"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { AutoScalingGroupName = var.asg_name }
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 3
  threshold           = var.alert_cpu_pct
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# 2) 5xx per minute above the variant threshold
resource "aws_cloudwatch_metric_alarm" "http_5xx" {
  alarm_name          = "${var.prefix}-5xx-above-${var.alert_5xx_per_min}-per-min"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_Target_5XX_Count"
  dimensions          = { LoadBalancer = var.alb_arn_suffix }
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = var.alert_5xx_per_min
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# 3) unhealthy targets
resource "aws_cloudwatch_metric_alarm" "unhealthy" {
  alarm_name          = "${var.prefix}-unhealthy-targets"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  dimensions          = { LoadBalancer = var.alb_arn_suffix, TargetGroup = var.tg_arn_suffix }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# 4) p95 latency
resource "aws_cloudwatch_metric_alarm" "p95" {
  alarm_name          = "${var.prefix}-p95-latency-above-1s"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "TargetResponseTime"
  dimensions          = { LoadBalancer = var.alb_arn_suffix }
  extended_statistic  = "p95"
  period              = 60
  evaluation_periods  = 3
  threshold           = 1
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# 5) MySQL replication lag (custom metric published by the replica every minute)
resource "aws_cloudwatch_metric_alarm" "repl_lag" {
  alarm_name          = "${var.prefix}-replication-lag-above-300s"
  namespace           = "${var.prefix}/MySQL"
  metric_name         = "ReplicationLagSeconds"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 300
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# 6) DB data disk usage (CloudWatch agent)
resource "aws_cloudwatch_metric_alarm" "db_disk" {
  count               = 2
  alarm_name          = "${var.prefix}-db-${count.index == 0 ? "primary" : "replica"}-disk-above-80"
  namespace           = "CWAgent"
  metric_name         = "disk_used_percent"
  dimensions          = { InstanceId = var.db_instance_ids[count.index], path = "/var/lib/mysql", fstype = "ext4", device = "nvme1n1" }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
}

# ---- logs (shipped by Fluent Bit DaemonSet and the CloudWatch agent on the DB VMs) ----
resource "aws_cloudwatch_log_group" "app" {
  name              = "/${var.prefix}/app"
  retention_in_days = 14
}
resource "aws_cloudwatch_log_group" "db" {
  name              = "/${var.prefix}/mysql"
  retention_in_days = 14
}
resource "aws_cloudwatch_log_group" "bootstrap" {
  name              = "/${var.prefix}/bootstrap"
  retention_in_days = 7
}
resource "aws_cloudwatch_query_definition" "trace_request" {
  name            = "${var.prefix}/trace-request-id"
  log_group_names = [aws_cloudwatch_log_group.app.name]
  query_string    = <<-EOT
    # set the id from the x-request-id response header / LB log
    parse @message /"request_id": ?"(?<rid>[^"]+)"/
    | filter rid = "PUT-REQUEST-ID-HERE"
    | sort @timestamp asc
    | display @timestamp, kubernetes.pod_name, rid, @message
  EOT
}
resource "aws_cloudwatch_query_definition" "errors" {
  name            = "${var.prefix}/5xx-last-hour"
  log_group_names = [aws_cloudwatch_log_group.app.name]
  query_string    = <<-EOT
    filter status >= 500
    | stats count(*) as errors by bin(1m), path
    | sort errors desc
  EOT
}

# ---- dashboard ----
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "${var.prefix}-platform"
  dashboard_body = jsonencode({
    widgets = [
      { type = "metric", x = 0, y = 0, width = 8, height = 6, properties = { title = "ALB requests / 5xx", region = var.region, stat = "Sum", period = 60,
        metrics = [["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.alb_arn_suffix], [".", "HTTPCode_Target_5XX_Count", ".", "."], [".", "HTTPCode_ELB_5XX_Count", ".", "."]] } },
      { type = "metric", x = 8, y = 0, width = 8, height = 6, properties = { title = "ALB latency p50 / p95", region = var.region, period = 60,
        metrics = [["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "p50" }], ["...", { stat = "p95" }]] } },
      { type = "metric", x = 16, y = 0, width = 8, height = 6, properties = { title = "Healthy / unhealthy targets", region = var.region, stat = "Maximum", period = 60,
        metrics = [["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", var.tg_arn_suffix, "LoadBalancer", var.alb_arn_suffix], [".", "UnHealthyHostCount", ".", ".", ".", "."]] } },
      { type = "metric", x = 0, y = 6, width = 8, height = 6, properties = { title = "Node CPU (agents ASG) - alarm ${var.alert_cpu_pct}%", region = var.region, stat = "Average", period = 60,
        metrics = [["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.asg_name]], annotations = { horizontal = [{ value = var.alert_cpu_pct, label = "alarm" }] } } },
      { type = "metric", x = 8, y = 6, width = 8, height = 6, properties = { title = "ASG in-service nodes", region = var.region, stat = "Average", period = 60,
        metrics = [["AWS/AutoScaling", "GroupInServiceInstances", "AutoScalingGroupName", var.asg_name], [".", "GroupDesiredCapacity", ".", "."]] } },
      { type = "metric", x = 16, y = 6, width = 8, height = 6, properties = { title = "MySQL replication lag (s)", region = var.region, stat = "Maximum", period = 60,
        metrics = [["${var.prefix}/MySQL", "ReplicationLagSeconds"], [".", "ThreadsConnected"]] } },
      { type = "metric", x = 0, y = 12, width = 12, height = 6, properties = { title = "DB data disk used %", region = var.region, stat = "Maximum", period = 300,
        metrics = [for i, id in var.db_instance_ids : ["CWAgent", "disk_used_percent", "InstanceId", id, "path", "/var/lib/mysql", "fstype", "ext4", "device", "nvme1n1"]] } },
      { type = "log", x = 12, y = 12, width = 12, height = 6, properties = { title = "App 5xx (logs)", region = var.region, view = "table",
        query = "SOURCE '/${var.prefix}/app' | filter status >= 500 | stats count(*) as n by path | sort n desc" } },
    ]
  })
}

resource "aws_budgets_budget" "monthly" {
  count        = var.enable_budget ? 1 : 0
  name         = "${var.prefix}-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
  }
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
  }
}
