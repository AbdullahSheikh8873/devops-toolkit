output "resource_group_name" {
  description = "Resource group of the workspace and alerts."
  value       = local.resource_group_name
}

output "log_analytics_workspace_id" {
  description = "Resource ID of the Log Analytics workspace (log_analytics_workspace_id input of the other folders)."
  value       = azurerm_log_analytics_workspace.this.id
}

output "log_analytics_workspace_name" {
  description = "Name of the workspace."
  value       = azurerm_log_analytics_workspace.this.name
}

output "log_analytics_workspace_customer_id" {
  description = "Workspace (customer) ID used by agents and KQL queries (az monitor log-analytics query --workspace)."
  value       = azurerm_log_analytics_workspace.this.workspace_id
}

output "application_insights_id" {
  description = "Resource ID of Application Insights, or null."
  value       = try(azurerm_application_insights.this[0].id, null)
}

output "application_insights_connection_string" {
  description = "Application Insights connection string (APPLICATIONINSIGHTS_CONNECTION_STRING app setting). Sensitive: read with terraform output -raw."
  value       = try(azurerm_application_insights.this[0].connection_string, null)
  sensitive   = true
}

output "action_group_id" {
  description = "Resource ID of the email action group, for alerts created in other folders."
  value       = azurerm_monitor_action_group.this.id
}

output "metric_alert_ids" {
  description = "Metric alert IDs keyed by <vm|app>:<resource name>."
  value = merge(
    { for k, a in azurerm_monitor_metric_alert.vm_cpu : "vm:${k}" => a.id },
    { for k, a in azurerm_monitor_metric_alert.app_5xx : "app:${k}" => a.id },
  )
}
