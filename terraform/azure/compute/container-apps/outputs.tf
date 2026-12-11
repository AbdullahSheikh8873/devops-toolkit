output "resource_group_name" {
  description = "Resource group of the environment and app."
  value       = local.resource_group_name
}

output "environment_id" {
  description = "Container Apps environment ID (deploy more apps into it)."
  value       = azurerm_container_app_environment.this.id
}

output "environment_default_domain" {
  description = "Default DNS domain of the environment."
  value       = azurerm_container_app_environment.this.default_domain
}

output "container_app_id" {
  description = "Container app resource ID."
  value       = azurerm_container_app.this.id
}

output "container_app_name" {
  description = "Container app name (az containerapp ... --name)."
  value       = azurerm_container_app.this.name
}

output "url" {
  description = "HTTPS URL of the app (internal to the environment when external_ingress = false)."
  value       = "https://${azurerm_container_app.this.ingress[0].fqdn}"
}

output "identity_id" {
  description = "User-assigned identity of the app (ACR pull; grant it roles for other Azure resources)."
  value       = azurerm_user_assigned_identity.app.id
}

output "identity_client_id" {
  description = "Client ID of the user-assigned identity (AZURE_CLIENT_ID for Azure SDKs in the container)."
  value       = azurerm_user_assigned_identity.app.client_id
}

output "system_principal_id" {
  description = "Object ID of the app's system-assigned identity."
  value       = azurerm_container_app.this.identity[0].principal_id
}

output "log_analytics_workspace_id" {
  description = "Log Analytics workspace receiving the environment's logs."
  value       = local.log_analytics_workspace_id
}
