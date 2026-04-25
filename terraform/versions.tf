terraform {
  required_version = ">= 1.5.0"
  # Remote state file (S3) and state lock (DynamoDB). All settings come from a local
  # backend.hcl (copy backend.hcl.example, then: terraform init -backend-config=backend.hcl)
  # Create the bucket + lock table first: terraform/bootstrap/
  backend "s3" {}

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}
