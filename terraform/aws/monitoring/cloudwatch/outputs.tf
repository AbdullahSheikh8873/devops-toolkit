output "log_group_names" {
  description = "Log group names by key. Pass to applications (e.g. compute/lambda, compute/ecs) or the CloudWatch agent."
  value       = { for k, g in aws_cloudwatch_log_group.this : k => g.name }
}

output "log_group_arns" {
  description = "Log group ARNs by key."
  value       = { for k, g in aws_cloudwatch_log_group.this : k => g.arn }
}

output "alarm_arns" {
  description = "ARNs of every metric alarm created here."
  value       = local.metric_alarm_arns
}

output "alarm_names" {
  description = "Names of every metric alarm created here (useful for monitoring/user-notifications and CodeDeploy alarm rollback)."
  value       = local.metric_alarm_names
}

output "composite_alarm_arn" {
  description = "Composite alarm ARN (null when not created)."
  value       = one(aws_cloudwatch_composite_alarm.any[*].arn)
}

output "dashboard_url" {
  description = "Console URL of the dashboard (null when disabled)."
  value       = var.enable_dashboard ? "https://${var.region}.console.aws.amazon.com/cloudwatch/home?region=${var.region}#dashboards/dashboard/${aws_cloudwatch_dashboard.this[0].dashboard_name}" : null
}
