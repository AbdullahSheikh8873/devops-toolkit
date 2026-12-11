output "resource_group_names" {
  description = "Resource group names keyed like var.resource_groups. Input resource_group_name for every other Azure folder: terraform output -json resource_group_names | jq -r .app"
  value       = { for k, rg in azurerm_resource_group.this : k => rg.name }
}

output "resource_group_ids" {
  description = "Resource group IDs keyed like var.resource_groups (scope for role assignments in foundation/rbac-identity)."
  value       = { for k, rg in azurerm_resource_group.this : k => rg.id }
}

output "resource_group_locations" {
  description = "Resource group regions keyed like var.resource_groups."
  value       = { for k, rg in azurerm_resource_group.this : k => rg.location }
}

output "locked_resource_groups" {
  description = "Keys of the resource groups that carry a CanNotDelete lock."
  value       = keys(azurerm_management_lock.this)
}
