output "resource_group_name" {
  description = "Resource group of the scale set."
  value       = local.resource_group_name
}

output "vmss_id" {
  description = "Resource ID of the scale set (Uniform or Flexible)."
  value       = local.vmss_id
}

output "vmss_name" {
  description = "Name of the scale set."
  value       = "vmss-${local.name_suffix}"
}

output "orchestration_mode" {
  description = "Orchestration mode in use."
  value       = var.orchestration_mode
}

output "principal_id" {
  description = "Object ID of the system-assigned identity (Uniform only; null for Flexible, which uses user_assigned_identity_ids)."
  value       = try(azurerm_linux_virtual_machine_scale_set.this[0].identity[0].principal_id, null)
}

output "autoscale_setting_id" {
  description = "Resource ID of the autoscale setting."
  value       = azurerm_monitor_autoscale_setting.this.id
}

output "list_instances_command" {
  description = "List the instances with their private IPs."
  value       = "az vmss nic list -g ${local.resource_group_name} --vmss-name vmss-${local.name_suffix} --query \"[].ipConfigurations[0].privateIPAddress\" -o tsv"
}
