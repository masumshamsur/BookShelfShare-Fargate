variable "project" {
  description = "Name prefix for every resource. Different from the EC2 version (bookshelfshare), so both labs can run in one account."
  type        = string
  default     = "bookshelf-ecs"

  # Lowercase because S3 bucket names must be; 20 characters max because the ALB and
  # target group names ("<project>-alb", "<project>-api") must stay within 32.
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,19}$", var.project))
    error_message = "Use 2-20 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "region" {
  description = "AWS region. CloudFront certificates and WAF for CloudFront must live in us-east-1, so keep it."
  type        = string
  default     = "us-east-1"

  validation {
    condition     = var.region == "us-east-1"
    error_message = "This project expects us-east-1 (CloudFront + WAF + ACM requirement)."
  }
}

variable "vpc_cidr" {
  description = "IP range for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

# ---------- Phase 2: database ----------

variable "db_multi_az" {
  description = "true = standby database in the second AZ (doubles the RDS cost). Turn on for the failover demo."
  type        = bool
  default     = false
}

# ---------- Phase 4: app tier (ECS Fargate) ----------

variable "image_tag" {
  description = "Image tag Terraform puts in the FIRST task definition (the one you push by hand in Phase 3). After that, CI/CD deploys new tags."
  type        = string
  default     = "v1"
}

variable "cpu_architecture" {
  description = "CPU type Fargate runs. X86_64 matches GitHub's standard runners. ARM64 (Graviton) is about 20% cheaper; then build with --platform linux/arm64."
  type        = string
  default     = "X86_64"

  validation {
    condition     = contains(["X86_64", "ARM64"], var.cpu_architecture)
    error_message = "Use X86_64 or ARM64."
  }
}

variable "task_cpu" {
  description = "CPU units per task (1024 = 1 vCPU)"
  type        = number
  default     = 256
}

variable "task_memory" {
  description = "Memory per task in MiB. Must be a valid pair with task_cpu (256 CPU allows 512, 1024 or 2048)."
  type        = number
  default     = 512
}

variable "service_min" {
  type    = number
  default = 2
}

variable "service_desired" {
  type    = number
  default = 2
}

variable "service_max" {
  type    = number
  default = 4
}

variable "enable_container_insights" {
  description = "Per-task CPU/memory/network metrics in CloudWatch (small extra cost)"
  type        = bool
  default     = true
}

# ---------- Phase 5: edge ----------

variable "enable_waf" {
  description = "Attach AWS WAF to CloudFront (about $6/month, billed by the hour)"
  type        = bool
  default     = true
}

variable "domain_name" {
  description = "Optional custom domain, e.g. books.example.com. Leave empty to use the free *.cloudfront.net address."
  type        = string
  default     = ""
}

variable "hosted_zone_name" {
  description = "Route 53 hosted zone that owns domain_name, e.g. example.com. Only used when domain_name is set."
  type        = string
  default     = ""
}

# ---------- Phase 6: monitoring ----------

variable "alert_email" {
  description = "Email address that receives CloudWatch alarm notifications"
  type        = string
  default     = ""
}

# ---------- Phase 7: CI/CD ----------

variable "github_repo" {
  description = "GitHub repository in owner/name form, e.g. your-username/BookShelfShare-Fargate"
  type        = string
  default     = ""
}

variable "create_github_oidc_provider" {
  description = "Set true only if your AWS account does NOT already have the GitHub OIDC provider (one per account)."
  type        = bool
  default     = false
}
