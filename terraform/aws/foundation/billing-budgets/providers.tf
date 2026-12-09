# AWS Budgets and Cost Explorer are global services; their APIs live in us-east-1.
# Keep region = "us-east-1" unless you know your partition needs otherwise.
provider "aws" {
  region = var.region

  default_tags {
    tags = merge(var.tags, {
      Project     = var.project
      Environment = var.environment
      Owner       = var.owner
      ManagedBy   = "Terraform"
    })
  }
}
