output "resource_group_name" {
  description = "Resource group of the Application Gateway."
  value       = local.resource_group_name
}

output "application_gateway_id" {
  description = "Resource ID of the Application Gateway (target for diagnostic settings in monitoring/log-analytics-monitor)."
  value       = azurerm_application_gateway.this.id
}

output "application_gateway_name" {
  description = "Name of the Application Gateway."
  value       = azurerm_application_gateway.this.name
}

output "public_ip_address" {
  description = "Public IP of the gateway: point your DNS A record here (networking/dns-zone)."
  value       = azurerm_public_ip.agw.ip_address
}

output "public_fqdn" {
  description = "FQDN of the public IP when domain_name_label is set, otherwise null."
  value       = azurerm_public_ip.agw.fqdn
}

output "backend_address_pool_id" {
  description = "Backend pool ID (VMSS can join it through application_gateway_backend_address_pool_ids)."
  value       = one([for p in azurerm_application_gateway.this.backend_address_pool : p.id])
}

output "waf_policy_id" {
  description = "WAF policy ID (null unless enable_waf = true)."
  value       = try(azurerm_web_application_firewall_policy.this[0].id, null)
}

output "identity_principal_id" {
  description = "Principal ID of the gateway's user-assigned identity (HTTPS only); grant it Key Vault Secrets User if key_vault_id was null."
  value       = try(azurerm_user_assigned_identity.agw[0].principal_id, null)
}
