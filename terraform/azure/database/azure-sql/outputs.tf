output "resource_group_name" {
  description = "Resource group of the SQL server."
  value       = local.resource_group_name
}

output "server_id" {
  description = "Resource ID of the logical SQL server."
  value       = azurerm_mssql_server.this.id
}

output "server_name" {
  description = "Name of the logical SQL server."
  value       = azurerm_mssql_server.this.name
}

output "server_fqdn" {
  description = "Server host name for connection strings (<name>.database.windows.net)."
  value       = azurerm_mssql_server.this.fully_qualified_domain_name
}

output "database_id" {
  description = "Resource ID of the database (target for diagnostic settings and metric alerts)."
  value       = azurerm_mssql_database.this.id
}

output "database_name" {
  description = "Name of the database."
  value       = azurerm_mssql_database.this.name
}

output "administrator_login" {
  description = "SQL admin login (the password is in Key Vault, see admin_password_secret_id)."
  value       = azurerm_mssql_server.this.administrator_login
}

output "admin_password_secret_id" {
  description = "Versionless Key Vault secret ID of the SQL admin password (null without key_vault_id). Read it with az keyvault secret show --id <id>."
  value       = try(azurerm_key_vault_secret.admin_password[0].versionless_id, null)
}

output "server_principal_id" {
  description = "Principal ID of the server's system-assigned identity."
  value       = azurerm_mssql_server.this.identity[0].principal_id
}

output "entra_connection_string" {
  description = "ADO.NET connection string with Entra ID authentication (no password): use it from apps with a managed identity."
  value       = "Server=tcp:${azurerm_mssql_server.this.fully_qualified_domain_name},1433;Database=${azurerm_mssql_database.this.name};Authentication=Active Directory Default;Encrypt=True;TrustServerCertificate=False;"
}
