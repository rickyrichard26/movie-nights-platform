locals {
  roles = ["primary", "replica"]
  # fixed private IPs keep the user data free of dependency cycles (.10 in each db subnet)
  ips = [for c in var.db_subnet_cidrs : cidrhost(c, 10)]
}

resource "aws_ebs_volume" "data" {
  count             = 2
  availability_zone = var.azs[count.index]
  size              = 10
  type              = "gp3"
  encrypted         = true
  tags = {
    Name   = "${var.prefix}-mysql-data-${local.roles[count.index]}"
    Backup = "${var.prefix}-mysql" # DLM target tag
  }
}

resource "aws_instance" "db" {
  count                  = 2
  ami                    = var.ami_id
  instance_type          = var.instance_type
  subnet_id              = var.db_subnet_ids[count.index]
  private_ip             = local.ips[count.index]
  vpc_security_group_ids = [var.db_sg_id]
  iam_instance_profile   = var.profile # no keys on the box; no SSH key pair at all (SSM Session Manager)

  metadata_options {
    http_tokens                 = "required" # IMDSv2
    http_put_response_hop_limit = 1
  }
  root_block_device {
    encrypted   = true
    volume_size = 12
    volume_type = "gp3"
  }
  user_data_base64 = base64gzip(join("\n", [
    "#!/bin/bash",
    "export PREFIX='${var.prefix}' REGION='${var.region}' DB_ROLE='${local.roles[count.index]}'",
    "export PEER_IP='${local.ips[0]}' DATA_VOLUME_ID='${aws_ebs_volume.data[count.index].id}'",
    "export BACKUP_BUCKET='${var.backup_bucket}' BACKUP_EVERY_HOURS='${var.backup_interval_hours}'",
    "export PW_MIN_LENGTH='${var.password_min_length}'",
    file("${path.module}/../../../scripts/lib-common.sh"),
    "cat > /usr/local/bin/mysql-backup.sh <<'BACKUP_EOF'",
    file("${path.module}/../../../scripts/mysql-backup.sh"),
    "BACKUP_EOF",
    "cat > /tmp/roles.sql.tpl <<'SQL_EOF'",
    file("${path.module}/../../../app/sql/mysql_roles.sql"),
    "SQL_EOF",
    file("${path.module}/../../../scripts/db-bootstrap.sh"),
  ]))
  user_data_replace_on_change = true
  tags                        = { Name = "${var.prefix}-mysql-${local.roles[count.index]}", Role = "db-${local.roles[count.index]}" }
  lifecycle { ignore_changes = [ami] }
}

resource "aws_volume_attachment" "data" {
  count       = 2
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.data[count.index].id
  instance_id = aws_instance.db[count.index].id
}

# ---- scheduled snapshots of the data disks: every backup_interval_hours (RPO/2), kept retention_days ----
data "aws_iam_role" "dlm" {
  count = var.enable_dlm ? 1 : 0
  name  = var.dlm_role_name
}
resource "aws_dlm_lifecycle_policy" "mysql" {
  count              = var.enable_dlm ? 1 : 0
  description        = "${var.prefix} mysql data disk snapshots"
  execution_role_arn = data.aws_iam_role.dlm[0].arn
  state              = "ENABLED"
  policy_details {
    resource_types = ["VOLUME"]
    target_tags    = { Backup = "${var.prefix}-mysql" }
    schedule {
      name = "every-${var.backup_interval_hours}h"
      create_rule {
        interval      = var.backup_interval_hours
        interval_unit = "HOURS"
      }
      retain_rule {
        interval      = var.retention_days
        interval_unit = "DAYS"
      }
      copy_tags   = true
      tags_to_add = { SnapshotCreator = "dlm", Project = var.prefix }
    }
  }
}
