# =============================================================================
# BookShelfShare on ECS Fargate: root module
#
# Each "module" block below is one building block from docs/architecture.svg.
# You switch them on one phase at a time: select the commented block for the
# phase you are on, uncomment it (VS Code: Cmd + /), then run
#   terraform init      (only needed the first time a new module appears)
#   terraform plan
#   terraform apply
#
# How dependencies work: when one module reads another module's output
# (for example module.network.app_subnet_ids), Terraform knows it must build
# the first module before the second. Those references ARE the arrows in the diagram.
# =============================================================================

# ── PHASE 1: network (VPC, 6 subnets, IGW, NAT, route tables, security groups) ──
module "network" {
  source = "./modules/network"

  project  = var.project
  vpc_cidr = var.vpc_cidr
  azs      = local.azs
}

# ── PHASE 2: data tier (RDS PostgreSQL in the isolated DB subnets) ──
module "database" {
  source = "./modules/database"

  project       = var.project
  db_subnet_ids = module.network.db_subnet_ids
  db_sg_id      = module.network.db_sg_id
  multi_az      = var.db_multi_az
}

# ── PHASE 3: S3 web bucket + ECR repository (then push the first image by hand) ──
module "storage" {
  source = "./modules/storage"

  project = var.project
}

module "registry" {
  source = "./modules/registry"

  project = var.project
}

# ── PHASE 4: app tier (ALB, ECS cluster, task definition, Fargate service, 2 IAM roles) ──
# Needs the image from Phase 3 in ECR first, or the tasks cannot start.
module "app" {
  source = "./modules/app"

  project           = var.project
  vpc_id            = module.network.vpc_id
  public_subnet_ids = module.network.public_subnet_ids
  app_subnet_ids    = module.network.app_subnet_ids
  alb_sg_id         = module.network.alb_sg_id
  app_sg_id         = module.network.app_sg_id

  ecr_repository_url = module.registry.repository_url
  ecr_repository_arn = module.registry.repository_arn
  image_tag          = var.image_tag

  cpu_architecture          = var.cpu_architecture
  task_cpu                  = var.task_cpu
  task_memory               = var.task_memory
  service_min               = var.service_min
  service_desired           = var.service_desired
  service_max               = var.service_max
  enable_container_insights = var.enable_container_insights

  db_host       = module.database.address
  db_name       = module.database.db_name
  db_secret_arn = module.database.secret_arn

  web_bucket_name = module.storage.web_bucket_name
  web_bucket_arn  = module.storage.web_bucket_arn
}

# ── PHASE 5: edge (CloudFront, WAF, S3 bucket policy, optional custom domain) ──
module "edge" {
  source = "./modules/edge"

  project       = var.project
  alb_dns_name  = module.app.alb_dns_name
  origin_secret = module.app.origin_secret

  web_bucket_name            = module.storage.web_bucket_name
  web_bucket_arn             = module.storage.web_bucket_arn
  web_bucket_regional_domain = module.storage.web_bucket_regional_domain

  enable_waf       = var.enable_waf
  domain_name      = var.domain_name
  hosted_zone_name = var.hosted_zone_name
}

# ── PHASE 6: monitoring (SNS email alerts, CloudWatch alarms, dashboard) ──
module "monitoring" {
  source = "./modules/monitoring"

  project        = var.project
  alert_email    = var.alert_email
  cluster_name   = module.app.cluster_name
  service_name   = module.app.service_name
  alb_arn_suffix = module.app.alb_arn_suffix
  tg_arn_suffix  = module.app.tg_arn_suffix
  db_instance_id = module.database.instance_id
}

# ── PHASE 7: CI/CD (IAM role that GitHub Actions assumes through OIDC) ──
# module "cicd" {
#   source = "./modules/cicd"
#
#   project              = var.project
#   github_repo          = var.github_repo
#   create_oidc_provider = var.create_github_oidc_provider
#   ecr_repository_arn   = module.registry.repository_arn
#   ecs_service_arn      = module.app.service_arn
#   execution_role_arn   = module.app.execution_role_arn
#   task_role_arn        = module.app.task_role_arn
#   web_bucket_arn       = module.storage.web_bucket_arn
#   distribution_arn     = module.edge.distribution_arn
# }
