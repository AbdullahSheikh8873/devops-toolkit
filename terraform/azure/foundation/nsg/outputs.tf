output "resource_group_name" {
  description = "Resource group of the NSGs."
  value       = local.resource_group_name
}

output "nsg_ids" {
  description = "NSG IDs keyed like var.network_security_groups (input network_security_group_id for NIC-level association in compute folders)."
  value       = { for k, n in azurerm_network_security_group.this : k => n.id }
}

output "nsg_names" {
  description = "NSG names keyed like var.network_security_groups."
  value       = { for k, n in azurerm_network_security_group.this : k => n.name }
}

output "rules" {
  description = "Effective rules per NSG: \"<nsg>.<rule>\" => priority, direction, access and ports."
  value = {
    for k, r in local.rules : k => {
      priority = r.priority
      access   = r.access
      ports    = r.destination_port_ranges
      sources  = r.source_address_prefixes
    }
  }
}

output "subnet_associations" {
  description = "Subnet-to-NSG associations created, keyed \"<nsg>.<subnet label>\"."
  value       = { for k, a in azurerm_subnet_network_security_group_association.this : k => a.subnet_id }
}
