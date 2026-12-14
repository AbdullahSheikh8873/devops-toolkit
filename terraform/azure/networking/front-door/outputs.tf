output "resource_group_name" {
  description = "Resource group of the Front Door profile."
  value       = local.resource_group_name
}

output "profile_id" {
  description = "Resource ID of the Front Door profile (target for diagnostic settings)."
  value       = azurerm_cdn_frontdoor_profile.this.id
}

output "profile_resource_guid" {
  description = "Front Door ID (X-Azure-FDID header). Lock the origin to this Front Door by checking the header, e.g. App Service access restriction with service tag AzureFrontDoor.Backend + this ID."
  value       = azurerm_cdn_frontdoor_profile.this.resource_guid
}

output "endpoint_host_name" {
  description = "Default host name of the endpoint (<name>-<hash>.z01.azurefd.net). CNAME target for custom domains."
  value       = azurerm_cdn_frontdoor_endpoint.this.host_name
}

output "endpoint_url" {
  description = "HTTPS URL of the default endpoint."
  value       = "https://${azurerm_cdn_frontdoor_endpoint.this.host_name}"
}

output "custom_domain_validation_token" {
  description = "Value for the _dnsauth.<subdomain> TXT record when the domain is hosted outside Azure DNS (null without a custom domain)."
  value       = try(azurerm_cdn_frontdoor_custom_domain.this[0].validation_token, null)
}

output "firewall_policy_id" {
  description = "Front Door WAF policy ID (null unless enable_waf = true)."
  value       = try(azurerm_cdn_frontdoor_firewall_policy.this[0].id, null)
}
