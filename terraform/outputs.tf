# Uncomment each phase's outputs together with its module block in main.tf.

# ── PHASE 1 ──
output "vpc_id" {
  value = module.network.vpc_id
}

# ── PHASE 2 ──
output "db_endpoint" {
  value = module.database.address
}

output "db_secret_arn" {
  description = "Secrets Manager secret that RDS created for the master password"
  value       = module.database.secret_arn
}

# ── PHASE 3 ──
output "web_bucket" {
  value = module.storage.web_bucket_name
}

output "ecr_repository_url" {
  description = "Where you push the image: docker push <this>:<tag>"
  value       = module.registry.repository_url
}

# ── PHASE 4 ──
output "alb_dns_name" {
  value = module.app.alb_dns_name
}

output "ecs_cluster_name" {
  value = module.app.cluster_name
}

output "ecs_service_name" {
  value = module.app.service_name
}

output "task_family" {
  value = module.app.task_family
}

output "log_group" {
  value = module.app.log_group_name
}

output "origin_secret" {
  description = "Header value CloudFront sends to the ALB. Read it with: terraform output -raw origin_secret"
  value       = module.app.origin_secret
  sensitive   = true
}

# ── PHASE 5 ──
output "site_url" {
  value = module.edge.site_url
}

output "cloudfront_distribution_id" {
  value = module.edge.distribution_id
}

# ── PHASE 6 ──
output "dashboard_url" {
  value = module.monitoring.dashboard_url
}

# ── PHASE 7 ──
# output "github_actions_role_arn" {
#   value = module.cicd.role_arn
# }
