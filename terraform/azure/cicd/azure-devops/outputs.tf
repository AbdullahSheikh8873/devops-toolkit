output "resource_group_name" {
  description = "Resource group of the pipeline managed identity."
  value       = local.resource_group_name
}

output "devops_project_id" {
  description = "Azure DevOps project ID."
  value       = azuredevops_project.this.id
}

output "devops_project_url" {
  description = "Web URL of the Azure DevOps project."
  value       = "${trimsuffix(var.azure_devops_org_url, "/")}/${urlencode(azuredevops_project.this.name)}"
}

output "repository_clone_url" {
  description = "HTTPS clone URL of the Azure Repos repository (null with GitHub)."
  value       = try(azuredevops_git_repository.this[0].remote_url, null)
}

output "pipeline_ids" {
  description = "Build definition IDs keyed by ci / cd."
  value       = { for k, b in azuredevops_build_definition.this : k => b.id }
}

output "service_connection_id" {
  description = "ID of the Azure Resource Manager service connection."
  value       = azuredevops_serviceendpoint_azurerm.this.id
}

output "service_connection_name" {
  description = "Name of the service connection (azureServiceConnection in the YAML files)."
  value       = azuredevops_serviceendpoint_azurerm.this.service_endpoint_name
}

output "pipeline_identity_client_id" {
  description = "Client ID of the managed identity the service connection signs in as."
  value       = azurerm_user_assigned_identity.pipeline.client_id
}

output "pipeline_identity_principal_id" {
  description = "Principal (object) ID of the pipeline identity, for extra role assignments in other folders."
  value       = azurerm_user_assigned_identity.pipeline.principal_id
}

output "variable_group_id" {
  description = "ID of the pipeline variable group."
  value       = azuredevops_variable_group.this.id
}

output "environment_ids" {
  description = "Azure DevOps environment IDs keyed by name."
  value       = { for k, e in azuredevops_environment.this : k => e.id }
}
