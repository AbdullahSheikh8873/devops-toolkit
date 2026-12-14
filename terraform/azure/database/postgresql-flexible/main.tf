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

  # Server names are global (<name>.postgres.database.azure.com).
  server_name = "psql-${local.name_suffix}-${random_string.suffix.result}"
  is_private  = var.network_mode == "private"

  # Private mode needs a private DNS zone ending in .postgres.database.azure.com linked to the VNet.
  create_private_dns_zone = local.is_private && var.private_dns_zone_id == null
  private_dns_zone_id     = local.is_private ? coalesce(var.private_dns_zone_id, try(azurerm_private_dns_zone.this[0].id, null)) : null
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

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-psql")
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# Private DNS (private mode only)
# ---------------------------------------------------------------------------
resource "azurerm_private_dns_zone" "this" {
  count = local.create_private_dns_zone ? 1 : 0

  name                = "${local.server_name}.private.postgres.database.azure.com"
  resource_group_name = local.resource_group_name
  tags                = local.common_tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "this" {
  count = local.create_private_dns_zone ? 1 : 0

  name                = "vnetlink-${local.server_name}"
  private_dns_zone_id = azurerm_private_dns_zone.this[0].id
  virtual_network_id  = var.virtual_network_id
  tags                = local.common_tags
}

# ---------------------------------------------------------------------------
# Flexible server
# ---------------------------------------------------------------------------
# prevent_destroy cannot be a variable; backups and enable_delete_lock protect the data.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_postgresql_flexible_server" "this" {
  #checkov:skip=CKV_AZURE_136:Geo-redundant backups double backup storage cost; it is a variable (geo_redundant_backup_enabled).
  #checkov:skip=CKV2_AZURE_57:Private access is a variable (network_mode = "private": VNet integration); public mode is limited to firewall_rules.
  name                          = local.server_name
  resource_group_name           = local.resource_group_name
  location                      = var.location
  version                       = var.postgresql_version
  sku_name                      = var.sku_name
  zone                          = var.zone
  storage_mb                    = var.storage_mb
  auto_grow_enabled             = true
  backup_retention_days         = var.backup_retention_days
  geo_redundant_backup_enabled  = var.geo_redundant_backup_enabled
  public_network_access_enabled = !local.is_private
  delegated_subnet_id           = local.is_private ? var.delegated_subnet_id : null
  private_dns_zone_id           = local.private_dns_zone_id

  administrator_login    = var.administrator_login
  administrator_password = random_password.admin.result

  authentication {
    password_auth_enabled         = true
    active_directory_auth_enabled = true
    tenant_id                     = data.azurerm_client_config.current.tenant_id
  }

  dynamic "high_availability" {
    for_each = var.enable_high_availability ? [1] : []

    content {
      mode                      = "ZoneRedundant"
      standby_availability_zone = var.standby_availability_zone
    }
  }

  maintenance_window {
    day_of_week  = 0
    start_hour   = 2
    start_minute = 0
  }

  tags = local.common_tags

  # Azure swaps zones on an HA failover; do not fight it on the next apply.
  lifecycle {
    ignore_changes = [zone, high_availability[0].standby_availability_zone]
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.this]
}

resource "azurerm_postgresql_flexible_server_configuration" "this" {
  for_each = var.server_configurations

  name      = each.key
  server_id = azurerm_postgresql_flexible_server.this.id
  value     = each.value
}

resource "azurerm_postgresql_flexible_server_active_directory_administrator" "this" {
  count = var.entra_admin_object_id != null ? 1 : 0

  server_name         = azurerm_postgresql_flexible_server.this.name
  resource_group_name = local.resource_group_name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  object_id           = var.entra_admin_object_id
  principal_name      = var.entra_admin_name
  principal_type      = var.entra_admin_principal_type
}

# Public mode only: firewall rules (empty = nobody from the internet).
resource "azurerm_postgresql_flexible_server_firewall_rule" "this" {
  for_each = local.is_private ? {} : var.firewall_rules

  name             = each.key
  server_id        = azurerm_postgresql_flexible_server.this.id
  start_ip_address = each.value.start_ip_address
  end_ip_address   = each.value.end_ip_address
}

resource "azurerm_postgresql_flexible_server_firewall_rule" "azure_services" {
  #checkov:skip=CKV2_AZURE_26:Opt-in only (allow_azure_services, default false); this is Azure's documented 0.0.0.0 "Allow Azure services" rule, not an internet-wide range.
  count = !local.is_private && var.allow_azure_services ? 1 : 0

  name             = "AllowAllAzureServicesAndResourcesWithinAzureIps"
  server_id        = azurerm_postgresql_flexible_server.this.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

# Protected by the server's backups and enable_delete_lock (prevent_destroy cannot be a variable).
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_postgresql_flexible_server_database" "this" {
  for_each = toset(var.databases)

  name      = each.value
  server_id = azurerm_postgresql_flexible_server.this.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}

resource "azurerm_management_lock" "server" {
  count = var.enable_delete_lock ? 1 : 0

  name       = "lock-${azurerm_postgresql_flexible_server.this.name}"
  scope      = azurerm_postgresql_flexible_server.this.id
  lock_level = "CanNotDelete"
  notes      = "Protects the PostgreSQL server from deletion. Remove this lock before destroying."
}

# ---------------------------------------------------------------------------
# Admin password in Key Vault
# ---------------------------------------------------------------------------
resource "azurerm_key_vault_secret" "admin_password" {
  #checkov:skip=CKV_AZURE_41:A fixed expiry would break the application on that date; rotate the password and update the secret instead.
  count = var.key_vault_id != null ? 1 : 0

  name         = "${local.server_name}-admin-password"
  value        = random_password.admin.result
  key_vault_id = var.key_vault_id
  content_type = "PostgreSQL admin password for ${var.administrator_login}@${local.server_name}"
  tags         = local.common_tags
}
