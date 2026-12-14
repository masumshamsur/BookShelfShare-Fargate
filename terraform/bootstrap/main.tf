# Run this ONCE, before anything else (Phase 1, step 1).
# It creates the S3 bucket that stores Terraform's state file for the main project.
# This folder keeps its own small state file locally. That is fine: it only holds one bucket.

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "tfstate" {
  bucket = "bookshelf-ecs-tfstate-${data.aws_caller_identity.current.account_id}"

  # Lets "terraform destroy" delete the bucket even when it still holds old state files.
  # Fine for a practice project; leave it out for real work.
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket                  = aws_s3_bucket.tfstate.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "state_bucket_name" {
  description = "Copy this into the backend block in ../versions.tf"
  value       = aws_s3_bucket.tfstate.bucket
}
