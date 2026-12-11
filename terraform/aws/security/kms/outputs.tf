output "key_id" {
  description = "Key ID."
  value       = aws_kms_key.this.key_id
}

output "key_arn" {
  description = "Key ARN. Input kms_key_arn / kms_key_id for s3, sns, sqs, rds, secrets-manager, ssm-parameter-store, cloudtrail, cloudwatch (log groups), codepipeline and more."
  value       = aws_kms_key.this.arn
}

output "alias_name" {
  description = "Primary alias name (alias/<project>-<env>-<name>)."
  value       = aws_kms_alias.this.name
}

output "alias_arn" {
  description = "Primary alias ARN."
  value       = aws_kms_alias.this.arn
}

output "additional_alias_names" {
  description = "Extra alias names."
  value       = [for a in aws_kms_alias.additional : a.name]
}
