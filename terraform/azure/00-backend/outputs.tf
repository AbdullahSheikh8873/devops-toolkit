output "resource_group_name" {
  description = "Resource group of the state account. Use it as `resource_group_name` in every backend.tf."
  value       = azurerm_resource_group.state.name
}

output "storage_account_name" {
  description = "Storage account that stores Terraform state. Use it as `storage_account_name` in every backend.tf."
  value       = azurerm_storage_account.state.name
}

output "storage_account_id" {
  description = "Resource ID of the state storage account (scope for extra role assignments)."
  value       = azurerm_storage_account.state.id
}

output "container_name" {
  description = "Blob container that holds the state files. Use it as `container_name` in every backend.tf."
  value       = azurerm_storage_container.state.name
}

output "location" {
  description = "Region of the state account."
  value       = azurerm_resource_group.state.location
}

output "backend_config_example" {
  description = "Ready-to-paste backend block. Replace the key with \"<cloud>/<category>/<service>/terraform.tfstate\"."
  value       = <<-EOT
    terraform {
      backend "azurerm" {
        resource_group_name  = "${azurerm_resource_group.state.name}"
        storage_account_name = "${azurerm_storage_account.state.name}"
        container_name       = "${azurerm_storage_container.state.name}"
        key                  = "azure/foundation/vnet/terraform.tfstate"
        use_azuread_auth     = true
      }
    }
  EOT
}
