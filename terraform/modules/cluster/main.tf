locals {
  server_ip  = cidrhost(var.app_subnet_cidrs[0], 10)
  k3s_ver    = "v1.31.4+k3s1"
  common_env = <<-EOT
    #!/bin/bash
    export PREFIX='${var.prefix}' REGION='${var.region}' K3S_VERSION='${local.k3s_ver}'
    export SERVER_IP='${local.server_ip}' K3S_TOKEN_PARAM='${var.k3s_token_param}'
    export SSM_BASE='${var.secret_param_paths}' FILES_BUCKET='${var.files_bucket}'
    export ARTIFACTS_BUCKET='${var.artifacts_bucket}' ECR_REPO='${var.ecr_repo_url}'
  EOT
  lib        = file("${path.module}/../../../scripts/lib-common.sh")
}

# ---- k3s server (control plane, single node: documented SPOF, ADR 0003) ----
resource "aws_instance" "server" {
  ami                    = var.ami_id
  instance_type          = var.instance_type
  subnet_id              = var.app_subnet_ids[0]
  private_ip             = local.server_ip
  vpc_security_group_ids = [var.app_sg_id]
  iam_instance_profile   = var.profile
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2 # pods (boto3) reach the instance role through IMDSv2
  }
  root_block_device {
    encrypted   = true
    volume_size = 20
    volume_type = "gp3"
  }
  user_data_base64 = base64gzip(join("\n", [
    local.common_env,
    local.lib,
    "cat > /usr/local/bin/deploy-app.sh <<'DEPLOY_EOF'",
    file("${path.module}/../../../scripts/deploy-app.sh"),
    "DEPLOY_EOF",
    file("${path.module}/../../../scripts/k3s-server.sh"),
  ]))
  user_data_replace_on_change = true
  tags                        = { Name = "${var.prefix}-k3s-server", Role = "k3s-server" }
  lifecycle { ignore_changes = [ami] }
}

# ---- agents: launch template + ASG across 2 zones, join at boot with a token read from SSM ----
resource "aws_launch_template" "agent" {
  name_prefix            = "${var.prefix}-k3s-agent-"
  image_id               = var.ami_id
  instance_type          = var.instance_type
  vpc_security_group_ids = [var.app_sg_id]
  iam_instance_profile { name = var.profile }
  metadata_options {
    http_tokens                 = "required"
    http_endpoint               = "enabled"
    http_put_response_hop_limit = 2
  }
  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      encrypted   = true
      volume_size = 20
      volume_type = "gp3"
    }
  }
  user_data = base64gzip(join("\n", [local.common_env, local.lib, file("${path.module}/../../../scripts/k3s-agent.sh")]))
  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.prefix}-k3s-agent", Role = "k3s-agent", Project = var.prefix }
  }
  tag_specifications {
    resource_type = "volume"
    tags          = { Name = "${var.prefix}-k3s-agent-root", Project = var.prefix }
  }
  lifecycle { create_before_destroy = true }
}

resource "aws_autoscaling_group" "agents" {
  name                      = "${var.prefix}-agents"
  min_size                  = var.agents_min
  max_size                  = var.agents_max
  desired_capacity          = var.agents_min
  vpc_zone_identifier       = var.app_subnet_ids # both zones
  target_group_arns         = [var.target_group_arn]
  health_check_type         = "ELB"
  health_check_grace_period = 420
  enabled_metrics           = ["GroupInServiceInstances", "GroupDesiredCapacity"]
  metrics_granularity       = "1Minute"
  launch_template {
    id      = aws_launch_template.agent.id
    version = aws_launch_template.agent.latest_version
  }
  instance_refresh {
    strategy = "Rolling"
    preferences { min_healthy_percentage = 50 }
  }
  tag {
    key                 = "Project"
    value               = var.prefix
    propagate_at_launch = true
  }
  tag {
    key                 = "Name"
    value               = "${var.prefix}-k3s-agent"
    propagate_at_launch = true
  }
  lifecycle { ignore_changes = [desired_capacity] }
  depends_on = [aws_instance.server]
}

# level-2 scaling for "scheduled-peaks": scheduled actions + target tracking (movie nights: Fri/Sat evenings)
resource "aws_autoscaling_policy" "cpu" {
  name                   = "${var.prefix}-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.agents.name
  policy_type            = "TargetTrackingScaling"
  target_tracking_configuration {
    predefined_metric_specification { predefined_metric_type = "ASGAverageCPUUtilization" }
    target_value = var.cpu_scale_target
  }
}
resource "aws_autoscaling_schedule" "peak_start" {
  count                  = var.traffic_pattern == "scheduled-peaks" ? 1 : 0
  scheduled_action_name  = "${var.prefix}-peak-start"
  autoscaling_group_name = aws_autoscaling_group.agents.name
  recurrence             = "30 17 * * 5,6" # Fri+Sat 17:30 (before the 19:00 movie slot)
  time_zone              = var.peak_timezone
  min_size               = max(var.agents_min, 3)
  max_size               = var.agents_max
  desired_capacity       = max(var.agents_min, 3)
}
resource "aws_autoscaling_schedule" "peak_end" {
  count                  = var.traffic_pattern == "scheduled-peaks" ? 1 : 0
  scheduled_action_name  = "${var.prefix}-peak-end"
  autoscaling_group_name = aws_autoscaling_group.agents.name
  recurrence             = "30 23 * * 5,6" # back to baseline after the last show
  time_zone              = var.peak_timezone
  min_size               = var.agents_min
  max_size               = var.agents_max
  desired_capacity       = var.agents_min
}
