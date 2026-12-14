output "resource_group_name" {
  description = "Resource group of the DNS zones."
  value       = local.resource_group_name
}

output "dns_zone_id" {
  description = "Public DNS zone ID (input dns_zone_id for networking/front-door): terraform output -raw dns_zone_id"
  value       = azurerm_dns_zone.public.id
}

output "dns_zone_name" {
  description = "Public DNS zone name."
  value       = azurerm_dns_zone.public.name
}

output "name_servers" {
  description = "Azure name servers of the public zone: set them as NS records at your registrar (or parent zone) to delegate the domain."
  value       = azurerm_dns_zone.public.name_servers
}

output "record_fqdns" {
  description = "FQDNs of the public A, CNAME and TXT records keyed by type and name."
  value = {
    a     = { for k, r in azurerm_dns_a_record.this : k => r.fqdn }
    cname = { for k, r in azurerm_dns_cname_record.this : k => r.fqdn }
    txt   = { for k, r in azurerm_dns_txt_record.this : k => r.fqdn }
  }
}

output "private_dns_zone_id" {
  description = "Private DNS zone ID (e.g. for private endpoint DNS zone groups), null without a private zone."
  value       = try(azurerm_private_dns_zone.this[0].id, null)
}

output "private_dns_zone_name" {
  description = "Private DNS zone name."
  value       = try(azurerm_private_dns_zone.this[0].name, null)
}
