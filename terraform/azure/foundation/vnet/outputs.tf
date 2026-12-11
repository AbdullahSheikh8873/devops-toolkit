output "resource_group_name" {
  description = "Resource group of the VNet."
  value       = local.resource_group_name
}

output "vnet_id" {
  description = "Resource ID of the virtual network (input for private DNS zone links and peering)."
  value       = azurerm_virtual_network.this.id
}

output "vnet_name" {
  description = "Name of the virtual network."
  value       = azurerm_virtual_network.this.name
}

output "address_space" {
  description = "Address space of the virtual network."
  value       = azurerm_virtual_network.this.address_space
}

output "subnet_ids" {
  description = "Subnet IDs keyed like var.subnets. Input subnet_id for compute folders and subnets for foundation/nsg: terraform output -json subnet_ids | jq -r .app"
  value       = { for k, s in azurerm_subnet.this : k => s.id }
}

output "subnet_names" {
  description = "Subnet names keyed like var.subnets."
  value       = { for k, s in azurerm_subnet.this : k => s.name }
}

output "subnet_address_prefixes" {
  description = "Subnet address prefixes keyed like var.subnets (e.g. source CIDRs for NSG rules)."
  value       = { for k, s in azurerm_subnet.this : k => s.address_prefixes }
}

output "nat_gateway_id" {
  description = "NAT Gateway ID (null unless enable_nat_gateway = true)."
  value       = try(azurerm_nat_gateway.this[0].id, null)
}

output "nat_gateway_public_ip" {
  description = "Static outbound public IP of the NAT Gateway, e.g. for allow-lists on external services (null unless enable_nat_gateway = true)."
  value       = try(azurerm_public_ip.nat[0].ip_address, null)
}
