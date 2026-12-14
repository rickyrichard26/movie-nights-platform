data "aws_availability_zones" "this" { state = "available" }
data "aws_caller_identity" "me" {}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

locals {
  azs        = slice(data.aws_availability_zones.this.names, 0, 2)
  account_id = data.aws_caller_identity.me.account_id
  name       = var.prefix
}

module "network" {
  source   = "./modules/network"
  prefix   = local.name
  vpc_cidr = var.vpc_cidr
  azs      = local.azs
  nat_type = var.nat_type
  ami_id   = data.aws_ami.ubuntu.id
  profile  = var.instance_profile
}

module "storage" {
  source                = "./modules/storage"
  prefix                = local.name
  account_id            = local.account_id
  backup_retention_days = var.backup_retention_days
}

module "secrets" {
  source              = "./modules/secrets"
  prefix              = local.name
  password_min_length = var.password_min_length
  db_host             = module.database.primary_ip
}

module "database" {
  source                = "./modules/database"
  prefix                = local.name
  azs                   = local.azs
  ami_id                = data.aws_ami.ubuntu.id
  instance_type         = var.db_node_type
  profile               = var.instance_profile
  db_subnet_ids         = module.network.db_subnet_ids
  db_subnet_cidrs       = module.network.db_subnet_cidrs
  db_sg_id              = module.network.db_sg_id
  vpc_cidr              = var.vpc_cidr
  backup_bucket         = module.storage.backup_bucket
  backup_interval_hours = floor(var.rpo_hours / 2) # snapshots + dumps at half the RPO
  retention_days        = var.backup_retention_days
  password_min_length   = var.password_min_length
  enable_dlm            = var.enable_dlm
  dlm_role_name         = var.iam_role_name
  region                = var.region
}

module "alb" {
  source            = "./modules/alb"
  prefix            = local.name
  vpc_id            = module.network.vpc_id
  public_subnet_ids = module.network.public_subnet_ids
  alb_sg_id         = module.network.alb_sg_id
}

module "cluster" {
  source             = "./modules/cluster"
  prefix             = local.name
  azs                = local.azs
  ami_id             = data.aws_ami.ubuntu.id
  profile            = var.instance_profile
  instance_type      = var.k3s_node_type
  app_subnet_ids     = module.network.app_subnet_ids
  app_subnet_cidrs   = module.network.app_subnet_cidrs
  app_sg_id          = module.network.app_sg_id
  target_group_arn   = module.alb.target_group_arn
  agents_min         = var.agents_min
  agents_max         = var.agents_max
  traffic_pattern    = var.traffic_pattern
  cpu_scale_target   = var.alert_cpu_pct - 10 # node target tracking just below the alarm
  peak_timezone      = var.peak_timezone
  region             = var.region
  files_bucket       = module.storage.files_bucket
  artifacts_bucket   = module.storage.backup_bucket
  ecr_repo_url       = module.storage.ecr_repo_url
  k3s_token_param    = module.secrets.k3s_token_param
  secret_param_paths = module.secrets.param_prefix
}

module "monitoring" {
  source            = "./modules/monitoring"
  prefix            = local.name
  region            = var.region
  alert_email       = var.alert_email
  alert_cpu_pct     = var.alert_cpu_pct
  alert_5xx_per_min = var.alert_5xx_per_min
  alb_arn_suffix    = module.alb.alb_arn_suffix
  tg_arn_suffix     = module.alb.tg_arn_suffix
  asg_name          = module.cluster.asg_name
  db_instance_ids   = module.database.instance_ids
  monthly_budget    = var.monthly_budget_usd
  enable_budget     = var.enable_budget
}
