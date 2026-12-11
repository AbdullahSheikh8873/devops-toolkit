output "resource_group_name" {
  description = "Resource group of the managed identity."
  value       = local.resource_group_name
}

output "identity_id" {
  description = "Resource ID of the user-assigned managed identity. Attach it to VMs, App Service, Container Apps or AKS workloads."
  value       = azurerm_user_assigned_identity.this.id
}

output "identity_name" {
  description = "Name of the user-assigned managed identity."
  value       = azurerm_user_assigned_identity.this.name
}

output "identity_client_id" {
  description = "Client ID of the managed identity (AZURE_CLIENT_ID for SDKs, azure.workload.identity/client-id annotation on AKS)."
  value       = azurerm_user_assigned_identity.this.client_id
}

output "identity_principal_id" {
  description = "Object (principal) ID of the managed identity, for role assignments in other folders."
  value       = azurerm_user_assigned_identity.this.principal_id
}

output "tenant_id" {
  description = "Entra ID tenant ID (AZURE_TENANT_ID for azure/login)."
  value       = data.azurerm_client_config.current.tenant_id
}

output "subscription_id" {
  description = "Subscription the resources were deployed to (AZURE_SUBSCRIPTION_ID for azure/login)."
  value       = data.azurerm_client_config.current.subscription_id
}

output "custom_role_definition_id" {
  description = "Resource ID of the example custom role (null when create_custom_role = false)."
  value       = try(azurerm_role_definition.vm_operator[0].role_definition_resource_id, null)
}

output "role_assignment_ids" {
  description = "IDs of the role assignments from var.role_assignments, keyed by \"<scope>|<role>|<principal>\"."
  value       = { for k, ra in azurerm_role_assignment.this : k => ra.id }
}

output "github_client_id" {
  description = "Client ID of the GitHub Actions app registration (AZURE_CLIENT_ID for azure/login). Null unless enable_github_oidc = true."
  value       = try(azuread_application.github[0].client_id, null)
}

output "github_service_principal_object_id" {
  description = "Object ID of the GitHub Actions service principal, for role assignments elsewhere (e.g. state_contributor_principal_ids in 00-backend)."
  value       = try(azuread_service_principal.github[0].object_id, null)
}

output "github_federated_subjects" {
  description = "Token subjects GitHub Actions may sign in with."
  value       = var.enable_github_oidc || var.add_github_subjects_to_identity ? values(local.github_subjects) : []
}
