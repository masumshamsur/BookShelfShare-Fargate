# One private S3 bucket:
#   web -> the frontend files (index.html, app.js, ...) + book covers under covers/
#          Nobody reads it directly: CloudFront reads it (bucket policy added in Phase 5).
#
# The EC2 version also had an "artifacts" bucket for backend zips. Not needed here:
# the backend now ships as a container image in ECR (modules/registry).

data "aws_caller_identity" "current" {}

locals {
  suffix = data.aws_caller_identity.current.account_id # bucket names must be globally unique
}

resource "aws_s3_bucket" "web" {
  bucket        = "${var.project}-web-${local.suffix}"
  force_destroy = true # lab only: lets destroy delete a non-empty bucket
}

resource "aws_s3_bucket_public_access_block" "web" {
  bucket                  = aws_s3_bucket.web.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# The browser uploads covers straight to S3 with a short-lived presigned URL,
# so S3 has to accept a cross-origin PUT. Tighten allowed_origins to your site URL later.
resource "aws_s3_bucket_cors_configuration" "web" {
  bucket = aws_s3_bucket.web.id

  cors_rule {
    allowed_methods = ["PUT"]
    allowed_origins = ["*"]
    allowed_headers = ["Content-Type"]
    max_age_seconds = 300
  }
}
