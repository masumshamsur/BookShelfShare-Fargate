output "repository_url" {
  description = "123456789012.dkr.ecr.us-east-1.amazonaws.com/<project>/api"
  value       = aws_ecr_repository.api.repository_url
}

output "repository_arn" {
  value = aws_ecr_repository.api.arn
}

output "repository_name" {
  value = aws_ecr_repository.api.name
}
