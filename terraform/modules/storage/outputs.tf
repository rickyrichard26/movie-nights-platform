output "files_bucket" { value = local.buckets["files"] }
output "backup_bucket" { value = local.buckets["backups"] }
output "ecr_repo_url" { value = aws_ecr_repository.app.repository_url }
