output "alb_dns_name" { value = module.alb.dns_name }
output "files_bucket" { value = module.storage.files_bucket }
output "backup_bucket" { value = module.storage.backup_bucket }
output "ecr_repo_url" { value = module.storage.ecr_repo_url }
output "k3s_server_instance_id" { value = module.cluster.server_instance_id }
output "db_primary_instance_id" { value = module.database.instance_ids[0] }
output "db_replica_instance_id" { value = module.database.instance_ids[1] }
output "vpc_id" { value = module.network.vpc_id }
