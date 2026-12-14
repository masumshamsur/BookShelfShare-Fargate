variable "project" {
  type = string
}

variable "vpc_cidr" {
  type = string
}

variable "azs" {
  description = "Exactly two Availability Zone names"
  type        = list(string)

  validation {
    condition     = length(var.azs) == 2
    error_message = "Pass exactly two Availability Zones."
  }
}
