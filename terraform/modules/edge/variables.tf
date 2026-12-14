variable "project" {
  type = string
}

variable "alb_dns_name" {
  type = string
}

variable "origin_secret" {
  type      = string
  sensitive = true
}

variable "web_bucket_name" {
  type = string
}

variable "web_bucket_arn" {
  type = string
}

variable "web_bucket_regional_domain" {
  type = string
}

variable "enable_waf" {
  type    = bool
  default = true
}

variable "domain_name" {
  type    = string
  default = ""
}

variable "hosted_zone_name" {
  type    = string
  default = ""
}
