terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Local state for bootstrap only. After the bucket and lock table exist, the main
# stack under ../ uses the S3 backend.
provider "aws" {
  region = var.aws_region
}
