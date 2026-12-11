output "resource_group_name" {
  description = "Resource group of the function app."
  value       = local.resource_group_name
}

output "function_app_id" {
  description = "Resource ID of the function app."
  value       = local.function_app_id
}

output "function_app_name" {
  description = "Function app name (func azure functionapp publish <name>)."
  value       = "func-${local.name_suffix}"
}

output "url" {
  description = "Base URL of the function app. The sample exposes /api/hello (function key) and /api/health (anonymous)."
  value       = "https://${local.function_app_hostname}"
}

output "plan_type" {
  description = "Hosting plan in use (FlexConsumption or Consumption)."
  value       = var.plan_type
}

output "identity_id" {
  description = "User-assigned identity of the app (grant it roles on the resources your functions use)."
  value       = azurerm_user_assigned_identity.func.id
}

output "identity_principal_id" {
  description = "Object ID of the app identity, for role assignments in other folders."
  value       = azurerm_user_assigned_identity.func.principal_id
}

output "identity_client_id" {
  description = "Client ID of the app identity (set AZURE_CLIENT_ID in app settings when SDKs must pick this identity)."
  value       = azurerm_user_assigned_identity.func.client_id
}

output "storage_account_name" {
  description = "Storage account used by the Functions host."
  value       = azurerm_storage_account.func.name
}

output "application_insights_id" {
  description = "Application Insights resource ID."
  value       = azurerm_application_insights.this.id
}

output "log_analytics_workspace_id" {
  description = "Log Analytics workspace behind Application Insights (created here unless passed in)."
  value       = local.log_analytics_workspace_id
}
