terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Where Terraform keeps its state file: the S3 bucket you create in bootstrap/.
  # Variables are not allowed here, so replace ACCOUNT_ID with your 12-digit account ID
  # (the bootstrap output prints the full bucket name).
  # Different bucket and key from the EC2 version, so both labs can live in one account.
  backend "s3" {
    bucket       = "bookshelf-ecs-tfstate-842190336606"
    key          = "bookshelf-ecs/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true # S3 locking: stops two "terraform apply" runs at the same time
  }
}
