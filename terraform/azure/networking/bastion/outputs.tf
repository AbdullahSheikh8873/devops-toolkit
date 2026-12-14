output "resource_group_name" {
  description = "Resource group of Azure Bastion."
  value       = local.resource_group_name
}

output "bastion_id" {
  description = "Resource ID of Azure Bastion."
  value       = azurerm_bastion_host.this.id
}

output "bastion_name" {
  description = "Name of Azure Bastion (for az network bastion ssh --name)."
  value       = azurerm_bastion_host.this.name
}

output "dns_name" {
  description = "Bastion host DNS name."
  value       = azurerm_bastion_host.this.dns_name
}

output "public_ip_address" {
  description = "Public IP of Bastion (null for the Developer SKU)."
  value       = try(azurerm_public_ip.bastion[0].ip_address, null)
}

output "ssh_command_example" {
  description = "Native-client SSH through Bastion (Standard/Premium with tunneling_enabled); replace <vm_id> with compute/virtual-machine: terraform output -raw vm_id."
  value       = "az network bastion ssh --name ${azurerm_bastion_host.this.name} --resource-group ${local.resource_group_name} --target-resource-id <vm_id> --auth-type ssh-key --username azureuser --ssh-key ~/.ssh/id_ed25519"
}
