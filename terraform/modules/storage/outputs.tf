output "web_bucket_name" {
  value = aws_s3_bucket.web.bucket
}

output "web_bucket_arn" {
  value = aws_s3_bucket.web.arn
}

output "web_bucket_regional_domain" {
  value = aws_s3_bucket.web.bucket_regional_domain_name
}
