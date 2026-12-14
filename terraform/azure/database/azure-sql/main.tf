data "azurerm_client_config" "current" {}

locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  # Server names are global (<name>.database.windows.net).
  server_name   = "sql-${local.name_suffix}-${random_string.suffix.result}"
  database_name = coalesce(var.database_name, "sqldb-${local.name_suffix}")
  is_serverless = startswith(var.database_sku_name, "GP_S_")

  # Entra ID admin: explicit group/user, or the identity running Terraform.
  entra_admin_object_id = coalesce(var.entra_admin_object_id, data.azurerm_client_config.current.object_id)
  entra_admin_login     = coalesce(var.entra_admin_login, "terraform-deployer")

  auditing_enabled = var.auditing_storage_account_id != null
  # /subscriptions/.../storageAccounts/<name> -> https://<name>.blob.core.windows.net/
  auditing_blob_endpoint = local.auditing_enabled ? "https://${element(split("/", var.auditing_storage_account_id), length(split("/", var.auditing_storage_account_id)) - 1)}.blob.core.windows.net/" : null
}

resource "random_string" "suffix" {
  length  = 4
  lower   = true
  upper   = false
  numeric = true
  special = false
}

# Generated once and stored in Key Vault; never output.
resource "random_password" "admin" {
  length           = 32
  special          = true
  override_special = "!#%*-_=+"
  min_lower        = 2
  min_upper        = 2
  min_numeric      = 2
  min_special      = 2
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-sql")
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# Logical server
# ---------------------------------------------------------------------------
# prevent_destroy cannot be a variable; the database lock (enable_delete_lock) and backups protect the data.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_mssql_server" "this" {
  #checkov:skip=CKV2_AZURE_2:Vulnerability assessment is part of Microsoft Defender for SQL, a paid plan; enable it per subscription for production.
  #checkov:skip=CKV_AZURE_113:Public access is limited to firewall_rules (empty by default = no access); set public_network_access_enabled = false with a private endpoint for production.
  #checkov:skip=CKV2_AZURE_45:Microsoft Defender for SQL (vulnerability assessment) is a paid plan (~$15/server/month); turn it on at subscription level for production.
  name                          = local.server_name
  resource_group_name           = local.resource_group_name
  location                      = var.location
  version                       = "12.0"
  minimum_tls_version           = "1.2"
  public_network_access_enabled = var.public_network_access_enabled
  connection_policy             = "Default"

  administrator_login          = var.administrator_login
  administrator_login_password = random_password.admin.result

  azuread_administrator {
    login_username              = local.entra_admin_login
    object_id                   = local.entra_admin_object_id
    tenant_id                   = data.azurerm_client_config.current.tenant_id
    azuread_authentication_only = var.entra_authentication_only
  }

  # Used for auditing to storage without account keys.
  identity {
    type = "SystemAssigned"
  }

  tags = local.common_tags
}

# TDE with a service-managed key (on by default for every database; declared so it stays on).
resource "azurerm_mssql_server_transparent_data_encryption" "this" {
  server_id = azurerm_mssql_server.this.id
}

resource "azurerm_mssql_firewall_rule" "this" {
  for_each = var.firewall_rules

  name             = each.key
  server_id        = azurerm_mssql_server.this.id
  start_ip_address = each.value.start_ip_address
  end_ip_address   = each.value.end_ip_address
}

# The special 0.0.0.0 rule lets any Azure service (any tenant) through the firewall: off by default.
resource "azurerm_mssql_firewall_rule" "azure_services" {
  #checkov:skip=CKV2_AZURE_34:Opt-in only (allow_azure_services, default false); this is Azure's documented 0.0.0.0 "Allow Azure services" rule, not an internet-wide range.
  count = var.allow_azure_services ? 1 : 0

  name             = "AllowAllWindowsAzureIps"
  server_id        = azurerm_mssql_server.this.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

resource "azurerm_mssql_virtual_network_rule" "this" {
  for_each = var.allowed_subnet_ids

  name      = "vnet-${each.key}"
  server_id = azurerm_mssql_server.this.id
  subnet_id = each.value
}

# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------
# prevent_destroy cannot be a variable; backups (short-term retention) and enable_delete_lock protect the data.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_mssql_database" "this" {
  #checkov:skip=CKV_AZURE_224:Ledger tables are an application design choice (append-only, cannot be turned off); enable ledger_enabled per workload.
  #checkov:skip=CKV_AZURE_229:Zone redundancy is not available for Basic and costs extra on General Purpose; it is a variable (zone_redundant).
  name                 = local.database_name
  server_id            = azurerm_mssql_server.this.id
  sku_name             = var.database_sku_name
  max_size_gb          = var.max_size_gb
  collation            = "SQL_Latin1_General_CP1_CI_AS"
  zone_redundant       = var.zone_redundant
  storage_account_type = var.backup_storage_redundancy
  # Serverless only: pause after inactivity (billing drops to storage) and scale down to min_capacity vCores.
  auto_pause_delay_in_minutes = local.is_serverless ? var.serverless_auto_pause_delay_in_minutes : null
  min_capacity                = local.is_serverless ? var.serverless_min_capacity : null

  transparent_data_encryption_enabled = true

  short_term_retention_policy {
    retention_days = var.backup_retention_days
  }

  tags = local.common_tags
}

resource "azurerm_management_lock" "database" {
  count = var.enable_delete_lock ? 1 : 0

  name       = "lock-${azurerm_mssql_database.this.name}"
  scope      = azurerm_mssql_database.this.id
  lock_level = "CanNotDelete"
  notes      = "Protects the database from deletion. Remove this lock before destroying."
}

# ---------------------------------------------------------------------------
# Optional auditing to a storage account (managed identity, no account key)
# ---------------------------------------------------------------------------
resource "azurerm_role_assignment" "auditing" {
  count = local.auditing_enabled ? 1 : 0

  scope                = var.auditing_storage_account_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_mssql_server.this.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_mssql_server_extended_auditing_policy" "this" {
  count = local.auditing_enabled ? 1 : 0

  server_id = azurerm_mssql_server.this.id
  # azurerm 5.x name (storage_endpoint was removed).
  blob_storage_endpoint  = local.auditing_blob_endpoint
  retention_in_days      = var.auditing_retention_in_days
  log_monitoring_enabled = false

  depends_on = [azurerm_role_assignment.auditing]
}

# ---------------------------------------------------------------------------
# Admin password in Key Vault
# ---------------------------------------------------------------------------
resource "azurerm_key_vault_secret" "admin_password" {
  #checkov:skip=CKV_AZURE_41:A fixed expiry would break the application on that date; rotate the password with az sql server update and update the secret instead.
  count = var.key_vault_id != null ? 1 : 0

  name         = "${local.server_name}-admin-password"
  value        = random_password.admin.result
  key_vault_id = var.key_vault_id
  content_type = "SQL admin password for ${var.administrator_login}@${local.server_name}"
  tags         = local.common_tags
}
