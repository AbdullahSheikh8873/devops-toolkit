output "resource_group_name" {
  description = "Resource group of the storage account."
  value       = local.resource_group_name
}

output "storage_account_id" {
  description = "Resource ID of the storage account (scope for role assignments, target for diagnostic settings)."
  value       = azurerm_storage_account.this.id
}

output "storage_account_name" {
  description = "Name of the storage account."
  value       = azurerm_storage_account.this.name
}

output "primary_blob_endpoint" {
  description = "Blob service endpoint, e.g. https://<name>.blob.core.windows.net/."
  value       = azurerm_storage_account.this.primary_blob_endpoint
}

output "container_ids" {
  description = "Resource manager IDs of the containers, keyed by name."
  value       = { for k, c in azurerm_storage_container.this : k => c.id }
}

output "container_urls" {
  description = "Data-plane URLs of the containers, keyed by name."
  value       = { for k, c in azurerm_storage_container.this : k => c.url }
}

output "private_endpoint_ip" {
  description = "Private IP of the blob private endpoint (null unless enable_private_endpoint = true)."
  value       = try(azurerm_private_endpoint.blob[0].private_service_connection[0].private_ip_address, null)
}
