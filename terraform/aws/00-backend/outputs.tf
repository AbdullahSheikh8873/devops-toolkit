output "state_bucket_name" {
  description = "Name of the S3 bucket that stores Terraform state. Use it as `bucket` in every backend.tf."
  value       = aws_s3_bucket.state.id
}

output "state_bucket_arn" {
  description = "ARN of the Terraform state bucket."
  value       = aws_s3_bucket.state.arn
}

output "region" {
  description = "Region of the state bucket. Use it as `region` in every backend.tf."
  value       = var.region
}

output "kms_key_arn" {
  description = "ARN of the KMS key encrypting state (null when sse_algorithm = \"AES256\")."
  value       = local.kms_key_arn
}

output "dynamodb_lock_table_name" {
  description = "Name of the optional DynamoDB lock table (null unless create_dynamodb_lock_table = true)."
  value       = try(aws_dynamodb_table.lock[0].name, null)
}

output "state_access_policy_json" {
  description = "Least-privilege IAM policy JSON for principals that run Terraform with this backend."
  value       = data.aws_iam_policy_document.state_access.json
}

output "backend_config_example" {
  description = "Ready-to-paste backend block. Replace the key with \"<cloud>/<category>/<service>/terraform.tfstate\"."
  value       = <<-EOT
    terraform {
      backend "s3" {
        bucket       = "${aws_s3_bucket.state.id}"
        key          = "aws/foundation/vpc/terraform.tfstate"
        region       = "${var.region}"
        encrypt      = true
        use_lockfile = true%{if local.use_kms}
        kms_key_id   = "${local.kms_key_arn}"%{endif}%{if var.create_dynamodb_lock_table}
        # Terraform < 1.10 only (replace use_lockfile):
        # dynamodb_table = "${local.lock_table}"%{endif}
      }
    }
  EOT
}
