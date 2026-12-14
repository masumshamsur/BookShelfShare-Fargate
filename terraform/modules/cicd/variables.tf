variable "project" {
  type = string
}

variable "github_repo" {
  description = "owner/name"
  type        = string

  validation {
    condition     = can(regex("^[^/]+/[^/]+$", var.github_repo))
    error_message = "Use the form owner/name, e.g. your-username/BookShelfShare-Fargate."
  }
}

variable "create_oidc_provider" {
  type    = bool
  default = false
}

variable "ecr_repository_arn" {
  type = string
}

variable "ecs_service_arn" {
  type = string
}

variable "execution_role_arn" {
  type = string
}

variable "task_role_arn" {
  type = string
}

variable "web_bucket_arn" {
  type = string
}

variable "distribution_arn" {
  type = string
}
