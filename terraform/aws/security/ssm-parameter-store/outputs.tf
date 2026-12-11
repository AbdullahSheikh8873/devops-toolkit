output "path_prefix" {
  description = "Hierarchy prefix of every parameter. Read them all with: aws ssm get-parameters-by-path --path <prefix> --recursive --with-decryption"
  value       = local.path_prefix
}

output "parameter_names" {
  description = "Names of the String/StringList parameters by key."
  value       = { for k, p in aws_ssm_parameter.plain : k => p.name }
}

output "parameter_arns" {
  description = "ARNs of the String/StringList parameters by key."
  value       = { for k, p in aws_ssm_parameter.plain : k => p.arn }
}

output "secure_parameter_names" {
  description = "Names of the SecureString parameters by key (values are never output)."
  value       = { for k, p in aws_ssm_parameter.secure : k => p.name }
}

output "secure_parameter_arns" {
  description = "ARNs of the SecureString parameters by key. Usable as ECS task definition secrets (valueFrom)."
  value       = { for k, p in aws_ssm_parameter.secure : k => p.arn }
}

output "read_policy_arn" {
  description = "IAM policy that reads the hierarchy (null when create_read_policy = false). Attach it to application roles."
  value       = one(aws_iam_policy.read[*].arn)
}
