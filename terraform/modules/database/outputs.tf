output "address" {
  description = "DNS name of the database (no port)"
  value       = aws_db_instance.this.address
}

output "db_name" {
  value = aws_db_instance.this.db_name
}

output "instance_id" {
  value = aws_db_instance.this.identifier
}

output "secret_arn" {
  description = "Secrets Manager secret holding {username, password}"
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}
