# RDS PostgreSQL in the isolated DB subnets.
#
# The master password is generated and stored by RDS itself in AWS Secrets Manager
# (manage_master_user_password = true). Nobody types it, and it never appears in
# Terraform code or state. ECS reads it with the task EXECUTION role and injects it
# into each container as DB_PASSWORD when the task starts (modules/app/ecs.tf).

resource "aws_db_subnet_group" "this" {
  name        = "${var.project}-db"
  description = "Isolated DB subnets in two AZs"
  subnet_ids  = var.db_subnet_ids
}

resource "aws_db_instance" "this" {
  identifier     = "${var.project}-db"
  engine         = "postgres"
  engine_version = "16"
  instance_class = var.instance_class

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name                     = var.db_name
  username                    = var.username
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [var.db_sg_id]
  publicly_accessible    = false
  multi_az               = var.multi_az # true = synchronous standby copy in the other AZ

  backup_retention_period    = 1
  auto_minor_version_upgrade = true
  apply_immediately          = true

  # Lab settings so "terraform destroy" works quickly. Production: final snapshot + deletion protection.
  skip_final_snapshot = true
  deletion_protection = false
}
