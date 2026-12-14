output "resource_group_name" {
  description = "Resource group of the registry."
  value       = local.resource_group_name
}

output "acr_id" {
  description = "Resource ID of the registry. Input acr_id for compute/aks, compute/app-service and compute/container-apps: terraform output -raw acr_id"
  value       = azurerm_container_registry.this.id
}

output "acr_name" {
  description = "Name of the registry (az acr login --name <acr_name>)."
  value       = azurerm_container_registry.this.name
}

output "login_server" {
  description = "Login server for image references: <login_server>/<repository>:<tag>."
  value       = azurerm_container_registry.this.login_server
}

output "role_assignment_ids" {
  description = "IDs of the AcrPull / AcrPush role assignments, keyed by pull-<id> / push-<id>."
  value       = { for k, r in azurerm_role_assignment.this : k => r.id }
}
