output "api_id" {
  description = "HTTP API ID."
  value       = aws_apigatewayv2_api.this.id
}

output "api_endpoint" {
  description = "Default execute-api URL (unusable when disable_execute_api_endpoint = true)."
  value       = aws_apigatewayv2_api.this.api_endpoint
}

output "execution_arn" {
  description = "Execution ARN prefix, for Lambda permissions and IAM policies (execute-api:Invoke)."
  value       = aws_apigatewayv2_api.this.execution_arn
}

output "stage_invoke_url" {
  description = "Invoke URL of the $default stage."
  value       = aws_apigatewayv2_stage.default.invoke_url
}

output "custom_domain_url" {
  description = "https URL of the custom domain (null when not configured)."
  value       = var.custom_domain_name == null ? null : "https://${var.custom_domain_name}"
}

output "custom_domain_target" {
  description = "Regional target domain for a DNS record you create yourself (when zone_id is null)."
  value       = try(aws_apigatewayv2_domain_name.this[0].domain_name_configuration[0].target_domain_name, null)
}

output "access_log_group_name" {
  description = "CloudWatch log group with the access logs."
  value       = aws_cloudwatch_log_group.access.name
}
