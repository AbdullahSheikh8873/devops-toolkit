output "resource_group_name" {
  description = "Resource group of the PostgreSQL server."
  value       = local.resource_group_name
}

output "server_id" {
  description = "Resource ID of the flexible server (target for diagnostic settings and metric alerts)."
  value       = azurerm_postgresql_flexible_server.this.id
}

output "server_name" {
  description = "Name of the flexible server."
  value       = azurerm_postgresql_flexible_server.this.name
}

output "server_fqdn" {
  description = "Host name for connections (<name>.postgres.database.azure.com; resolves to a private IP in private mode)."
  value       = azurerm_postgresql_flexible_server.this.fqdn
}

output "administrator_login" {
  description = "Admin login (the password is in Key Vault, see admin_password_secret_id)."
  value       = azurerm_postgresql_flexible_server.this.administrator_login
}

output "admin_password_secret_id" {
  description = "Versionless Key Vault secret ID of the admin password (null without key_vault_id)."
  value       = try(azurerm_key_vault_secret.admin_password[0].versionless_id, null)
}

output "database_names" {
  description = "Databases created on the server."
  value       = [for d in azurerm_postgresql_flexible_server_database.this : d.name]
}

output "psql_command" {
  description = "psql connection example (the password comes from Key Vault through PGPASSWORD)."
  value       = "psql \"host=${azurerm_postgresql_flexible_server.this.fqdn} port=5432 dbname=${try(var.databases[0], "postgres")} user=${var.administrator_login} sslmode=require\""
}
