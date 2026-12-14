output "files_bucket" { value = aws_s3_bucket.this["files"].bucket }
output "backup_bucket" { value = aws_s3_bucket.this["backups"].bucket }
output "ecr_repo_url" { value = aws_ecr_repository.app.repository_url }
