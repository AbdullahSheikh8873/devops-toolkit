output "resource_group_name" {
  description = "Resource group of the VM."
  value       = local.resource_group_name
}

output "vm_id" {
  description = "Resource ID of the virtual machine."
  value       = azurerm_linux_virtual_machine.this.id
}

output "vm_name" {
  description = "Name of the virtual machine."
  value       = azurerm_linux_virtual_machine.this.name
}

output "private_ip" {
  description = "Private IP address of the VM."
  value       = azurerm_network_interface.this.private_ip_address
}

output "public_ip" {
  description = "Static public IP of the VM (null unless enable_public_ip = true)."
  value       = try(azurerm_public_ip.this[0].ip_address, null)
}

output "network_interface_id" {
  description = "NIC ID (e.g. to add the VM to a load balancer backend pool)."
  value       = azurerm_network_interface.this.id
}

output "principal_id" {
  description = "Object ID of the VM's system-assigned managed identity, for role assignments (e.g. Key Vault Secrets User)."
  value       = azurerm_linux_virtual_machine.this.identity[0].principal_id
}

output "ssh_command" {
  description = "SSH command (public IP when enabled, otherwise the private IP: run it from inside the VNet or through Bastion)."
  value       = "ssh ${var.admin_username}@${coalesce(try(azurerm_public_ip.this[0].ip_address, null), azurerm_network_interface.this.private_ip_address)}"
}

output "bastion_ssh_command" {
  description = "SSH through Azure Bastion (Standard SKU with native client support) without a public IP on the VM."
  value       = "az network bastion ssh --name <bastion name> --resource-group <bastion rg> --target-resource-id ${azurerm_linux_virtual_machine.this.id} --auth-type ssh-key --username ${var.admin_username} --ssh-key ~/.ssh/id_ed25519"
}
