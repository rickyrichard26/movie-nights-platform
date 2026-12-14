locals {
  buckets = {
    files   = "${var.prefix}-files-${var.account_id}"
    backups = "${var.prefix}-backups-${var.account_id}"
  }
}

# Learner Lab recovery only. Verify ownership of both existing buckets before planning.
# The lab SCP denies GetBucketObjectLockConfiguration on aws_s3_bucket refresh.
# Keep the physical buckets, with their configuration resources managed below.
removed {
  from = aws_s3_bucket.this
  lifecycle {
    destroy = false
  }
}
resource "aws_s3_bucket_public_access_block" "this" {
  for_each                = local.buckets
  bucket                  = each.value
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_ownership_controls" "this" {
  for_each = local.buckets
  bucket   = each.value
  rule { object_ownership = "BucketOwnerEnforced" }
}
resource "aws_s3_bucket_versioning" "this" {
  for_each = local.buckets
  bucket   = each.value
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = local.buckets
  bucket   = each.value
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}
resource "aws_s3_bucket_policy" "tls_only" {
  for_each = local.buckets
  bucket   = each.value
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = ["arn:aws:s3:::${each.value}", "arn:aws:s3:::${each.value}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.this]
}

# attachments: old versions expire, cold objects move to a cheaper class
resource "aws_s3_bucket_lifecycle_configuration" "files" {
  bucket = local.buckets["files"]
  rule {
    id     = "attachments-tiering"
    status = "Enabled"
    filter {}
    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
    noncurrent_version_expiration { noncurrent_days = 30 }
    abort_incomplete_multipart_upload { days_after_initiation = 7 }
  }
  depends_on = [aws_s3_bucket_versioning.this]
}
# logical backups + deploy artifacts: retention = variant backup_retention_days
resource "aws_s3_bucket_lifecycle_configuration" "backups" {
  bucket = local.buckets["backups"]
  rule {
    id     = "mysql-dumps-retention"
    status = "Enabled"
    filter { prefix = "mysql/" }
    expiration { days = var.backup_retention_days }
    noncurrent_version_expiration { noncurrent_days = 1 }
  }
  rule {
    id     = "artifacts-cleanup"
    status = "Enabled"
    filter { prefix = "k8s/" }
    noncurrent_version_expiration { noncurrent_days = 7 }
  }
  depends_on = [aws_s3_bucket_versioning.this]
}

resource "aws_ecr_repository" "app" {
  name                 = "${var.prefix}-app"
  image_tag_mutability = "IMMUTABLE" # tag = git SHA
  force_delete         = true
  image_scanning_configuration { scan_on_push = true }
  encryption_configuration { encryption_type = "AES256" }
}
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "keep the last 20 images"
      selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 20 }
      action       = { type = "expire" }
    }]
  })
}
