output "resource_group_name" {
  description = "Resource group of the plan and web app."
  value       = local.resource_group_name
}

output "service_plan_id" {
  description = "App Service plan ID (more apps can share it)."
  value       = azurerm_service_plan.this.id
}

output "web_app_id" {
  description = "Web app resource ID."
  value       = azurerm_linux_web_app.this.id
}

output "web_app_name" {
  description = "Web app name (az webapp deploy --name ...)."
  value       = azurerm_linux_web_app.this.name
}

output "url" {
  description = "HTTPS URL of the web app."
  value       = "https://${azurerm_linux_web_app.this.default_hostname}"
}

output "principal_id" {
  description = "Object ID of the web app's system-assigned identity, for role assignments in other folders."
  value       = azurerm_linux_web_app.this.identity[0].principal_id
}

output "outbound_ip_addresses" {
  description = "Possible outbound IPs of the app (allow-lists on databases or external APIs)."
  value       = azurerm_linux_web_app.this.possible_outbound_ip_address_list
}

output "staging_slot_url" {
  description = "HTTPS URL of the staging slot (null unless enable_staging_slot = true)."
  value       = try("https://${azurerm_linux_web_app_slot.staging[0].default_hostname}", null)
}

output "staging_slot_principal_id" {
  description = "Object ID of the staging slot's system-assigned identity (null unless enable_staging_slot = true)."
  value       = try(azurerm_linux_web_app_slot.staging[0].identity[0].principal_id, null)
}
