variable "project" {
  type = string
}

# ---------- from the network module ----------

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "app_subnet_ids" {
  type = list(string)
}

variable "alb_sg_id" {
  type = string
}

variable "app_sg_id" {
  type = string
}

# ---------- from the registry module ----------

variable "ecr_repository_url" {
  type = string
}

variable "ecr_repository_arn" {
  type = string
}

variable "image_tag" {
  description = "Tag of the image the first task definition uses (pushed by hand in Phase 3)"
  type        = string
}

# ---------- sizing ----------

variable "cpu_architecture" {
  type = string
}

variable "task_cpu" {
  type = number
}

variable "task_memory" {
  type = number
}

variable "service_min" {
  type = number
}

variable "service_desired" {
  type = number
}

variable "service_max" {
  type = number
}

variable "enable_container_insights" {
  type    = bool
  default = true
}

variable "enable_exec" {
  description = "Allow \"aws ecs execute-command\" shells into running tasks"
  type        = bool
  default     = true
}

# ---------- from the database module ----------

variable "db_host" {
  type = string
}

variable "db_name" {
  type = string
}

variable "db_secret_arn" {
  type = string
}

# ---------- from the storage module ----------

variable "web_bucket_name" {
  type = string
}

variable "web_bucket_arn" {
  type = string
}
