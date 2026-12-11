output "secret_arn" {
  description = "Secret ARN. Give it to applications (with read_policy_arn on their role) and to rotation Lambdas."
  value       = aws_secretsmanager_secret.this.arn
}

output "secret_name" {
  description = "Secret name (<project>-<env>/<name>)."
  value       = aws_secretsmanager_secret.this.name
}

output "secret_version_id" {
  description = "Version ID of the value written by Terraform."
  value       = local.use_rotation ? aws_secretsmanager_secret_version.rotated[0].version_id : aws_secretsmanager_secret_version.managed[0].version_id
}

output "username" {
  description = "Username stored in the secret."
  value       = var.username
}

output "read_policy_arn" {
  description = "IAM policy that reads only this secret (null when create_read_policy = false)."
  value       = one(aws_iam_policy.read[*].arn)
}

output "rotation_enabled" {
  description = "Whether rotation is configured."
  value       = local.use_rotation
}

output "get_secret_command" {
  description = "AWS CLI command that prints the secret value (needs secretsmanager:GetSecretValue)."
  value       = "aws secretsmanager get-secret-value --secret-id ${aws_secretsmanager_secret.this.name} --region ${var.region} --query SecretString --output text"
}
