terraform {
  required_version = ">= 1.6"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 5.80" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
    tls    = { source = "hashicorp/tls", version = "~> 4.0" }
  }
  # State holds generated passwords + the self-signed key. Default = LOCAL state (git-ignored).
  # Safer: copy backend.s3.tf.example to backend.s3.tf (versioned+encrypted bucket, lockfile).
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project = var.prefix
      Theme   = var.theme
    }
  }
}
