output "resource_group_name" {
  description = "Resource group of the Cosmos DB account."
  value       = local.resource_group_name
}

output "account_id" {
  description = "Resource ID of the Cosmos DB account (target for diagnostic settings)."
  value       = azurerm_cosmosdb_account.this.id
}

output "account_name" {
  description = "Name of the Cosmos DB account."
  value       = azurerm_cosmosdb_account.this.name
}

output "endpoint" {
  description = "Account endpoint for SDKs (https://<name>.documents.azure.com:443/). Authenticate with DefaultAzureCredential."
  value       = azurerm_cosmosdb_account.this.endpoint
}

output "database_name" {
  description = "Name of the SQL database."
  value       = azurerm_cosmosdb_sql_database.this.name
}

output "container_names" {
  description = "Names of the containers."
  value       = keys(azurerm_cosmosdb_sql_container.this)
}

output "capacity_mode" {
  description = "serverless or provisioned."
  value       = var.capacity_mode
}
