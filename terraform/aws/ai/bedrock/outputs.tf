output "guardrail_id" {
  description = "Guardrail ID (guardrailIdentifier in API calls)."
  value       = aws_bedrock_guardrail.this.guardrail_id
}

output "guardrail_arn" {
  description = "Guardrail ARN."
  value       = aws_bedrock_guardrail.this.guardrail_arn
}

output "guardrail_version" {
  description = "Published guardrail version (guardrailVersion in API calls)."
  value       = aws_bedrock_guardrail_version.this.version
}

output "invoke_policy_arn" {
  description = "ARN of the IAM policy that allows invoking the listed models and applying the guardrail."
  value       = aws_iam_policy.invoke.arn
}

output "invoke_role_arn" {
  description = "ARN of the invoke role (null when create_role = false)."
  value       = try(aws_iam_role.invoke[0].arn, null)
}

output "invoke_role_name" {
  description = "Name of the invoke role (null when create_role = false)."
  value       = try(aws_iam_role.invoke[0].name, null)
}

output "model_ids" {
  description = "Model IDs the invoke policy allows."
  value       = var.model_ids
}

output "invocation_log_bucket" {
  description = "S3 bucket with model invocation logs (null when logging is off)."
  value       = try(aws_s3_bucket.invocation_logs[0].id, null)
}

output "invocation_log_group" {
  description = "CloudWatch log group with model invocation logs (null when logging is off)."
  value       = try(aws_cloudwatch_log_group.invocation_logs[0].name, null)
}

output "invoke_command" {
  description = "Command that runs the sample script against the first model with the guardrail."
  value       = "python scripts/invoke.py --region ${var.region} --model-id ${var.model_ids[0]} --guardrail-id ${aws_bedrock_guardrail.this.guardrail_id} --guardrail-version ${aws_bedrock_guardrail_version.this.version} \"Summarise what a VPC is in two sentences.\""
}
