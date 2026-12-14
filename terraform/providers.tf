provider "aws" {
  region = var.region

  # Every AWS resource Terraform creates gets these tags automatically.
  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
    }
  }
}

# The two Availability Zones the whole stack is spread across.
data "aws_availability_zones" "available" {
  state = "available"

  # use1-az3 is an older us-east-1 zone with limited support for newer services.
  # Skipping it avoids "not supported in this Availability Zone" surprises.
  exclude_zone_ids = ["use1-az3"]
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}
