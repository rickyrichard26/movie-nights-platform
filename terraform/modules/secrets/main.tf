# Learner Lab fallback: SSM Parameter Store SecureString (Secrets Manager is blocked/limited).
# Values live in Terraform state too -> protect the state (git-ignored local state, or encrypted S3 backend).
locals {
  base     = "/${var.prefix}"
  db_users = toset(["admin", "app_rw", "app_ro", "repl"])
}

# Generated passwords always satisfy the variant policy: length >= 16 + symbol (+upper, lower, digit).
resource "random_password" "db" {
  for_each         = local.db_users
  length           = var.password_min_length + 8
  special          = true
  override_special = "!#%^*-_+="
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
}
resource "random_password" "secret_key" {
  length  = 48
  special = false
}
resource "random_password" "k3s_token" {
  length  = 48
  special = false
}

resource "aws_ssm_parameter" "db" {
  for_each = local.db_users
  name     = "${local.base}/db/${each.key}_password"
  type     = "SecureString"
  value    = random_password.db[each.key].result
}
resource "aws_ssm_parameter" "secret_key" {
  name  = "${local.base}/app/secret_key"
  type  = "SecureString"
  value = random_password.secret_key.result
}
resource "aws_ssm_parameter" "k3s_token" {
  name  = "${local.base}/k3s/token"
  type  = "SecureString"
  value = random_password.k3s_token.result
}
# not secret: the host the app talks to. The failover drill rewrites it.
resource "aws_ssm_parameter" "db_host" {
  name  = "${local.base}/db/host"
  type  = "String"
  value = var.db_host
  lifecycle { ignore_changes = [value] }
}
