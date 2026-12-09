output "monthly_budget_name" {
  description = "Name of the account-wide monthly cost budget."
  value       = aws_budgets_budget.monthly.name
}

output "monthly_budget_limit_usd" {
  description = "Monthly budget limit in USD."
  value       = aws_budgets_budget.monthly.limit_amount
}

output "service_budget_names" {
  description = "Names of the per-service budgets, keyed by the service_budgets key."
  value       = { for k, b in aws_budgets_budget.service : k => b.name }
}

output "anomaly_monitor_arn" {
  description = "ARN of the anomaly monitor the email subscription uses (created or existing; null when disabled)."
  value       = var.enable_anomaly_detection ? local.anomaly_monitor_arn : null
}

output "anomaly_subscription_arn" {
  description = "ARN of the cost anomaly email subscription (null when disabled)."
  value       = try(aws_ce_anomaly_subscription.email[0].arn, null)
}

output "active_cost_allocation_tags" {
  description = "Cost allocation tag keys activated by this folder."
  value       = keys(aws_ce_cost_allocation_tag.this)
}
