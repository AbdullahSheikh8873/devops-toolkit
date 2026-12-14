output "resource_group_name" {
  description = "Resource group of the key vault."
  value       = local.resource_group_name
}

output "key_vault_id" {
  description = "Resource ID of the vault. Input key_vault_id for compute/app-service, database/azure-sql, database/postgresql-flexible, networking/application-gateway: terraform output -raw key_vault_id"
  value       = azurerm_key_vault.this.id
}

output "key_vault_name" {
  description = "Name of the vault."
  value       = azurerm_key_vault.this.name
}

output "key_vault_uri" {
  description = "Vault URI for SDKs and Key Vault references (https://<name>.vault.azure.net/)."
  value       = azurerm_key_vault.this.vault_uri
}

output "example_secret_id" {
  description = "Versionless ID of the example secret (null when create_example_secret = false). App Service reference: @Microsoft.KeyVault(SecretUri=<id>)."
  value       = try(azurerm_key_vault_secret.example[0].versionless_id, null)
}

output "private_endpoint_ip" {
  description = "Private IP of the vault's private endpoint (null unless enable_private_endpoint = true)."
  value       = try(azurerm_private_endpoint.vault[0].private_service_connection[0].private_ip_address, null)
}
