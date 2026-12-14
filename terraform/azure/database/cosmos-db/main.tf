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

  # Account names are global (<name>.documents.azure.com), 3-44 chars.
  account_name  = "cosmos-${local.name_suffix}-${random_string.suffix.result}"
  is_serverless = var.capacity_mode == "serverless"
  is_continuous = startswith(var.backup_type, "Continuous")

  # Built-in "Cosmos DB Built-in Data Contributor" data-plane role.
  data_contributor_role_id = "00000000-0000-0000-0000-000000000002"
  data_contributors = merge(
    { for id in var.data_contributor_principal_ids : id => id },
    var.grant_current_principal_access ? { current = data.azurerm_client_config.current.object_id } : {}
  )
}

resource "random_string" "suffix" {
  length  = 4
  lower   = true
  upper   = false
  numeric = true
  special = false
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-cosmos")
  location = var.location
  tags     = local.common_tags
}

# prevent_destroy cannot be a variable; continuous backup and enable_delete_lock protect the data.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_cosmosdb_account" "this" {
  #checkov:skip=CKV_AZURE_100:Data is encrypted at rest with service-managed keys; a customer-managed key needs a Key Vault key and cannot be added later without migration.
  #checkov:skip=CKV_AZURE_101:The public endpoint is restricted by allowed_ip_ranges and, with local auth off, only Entra ID identities with a data role get in; add a private endpoint for production.
  #checkov:skip=CKV_AZURE_140:Local auth IS off by default (local_authentication_enabled = false); checkov 3.4 still reads local_authentication_disabled, which azurerm 5.0 removed.
  #checkov:skip=CKV_AZURE_99:Network filtering turns on as soon as allowed_ip_ranges is set; open by default so the folder works without knowing your IP (data access is Entra ID only).
  name                = local.account_name
  resource_group_name = local.resource_group_name
  location            = var.location
  offer_type          = "Standard"
  kind                = "GlobalDocumentDB"
  free_tier_enabled   = !local.is_serverless && var.free_tier_enabled

  minimal_tls_version = "Tls12"
  # azurerm 5.x name (local_authentication_disabled was removed). False = keys off, Entra ID RBAC only.
  local_authentication_enabled       = var.local_authentication_enabled
  access_key_metadata_writes_enabled = false

  public_network_access_enabled         = true
  ip_range_filter                       = var.allowed_ip_ranges
  network_acl_bypass_for_azure_services = false
  automatic_failover_enabled            = false

  dynamic "capabilities" {
    for_each = local.is_serverless ? ["EnableServerless"] : []

    content {
      name = capabilities.value
    }
  }

  consistency_policy {
    consistency_level       = var.consistency_level
    max_interval_in_seconds = var.consistency_level == "BoundedStaleness" ? 300 : null
    max_staleness_prefix    = var.consistency_level == "BoundedStaleness" ? 100000 : null
  }

  geo_location {
    location          = var.location
    failover_priority = 0
    zone_redundant    = var.zone_redundant
  }

  backup {
    type                = local.is_continuous ? "Continuous" : "Periodic"
    tier                = local.is_continuous ? var.backup_type : null
    interval_in_minutes = local.is_continuous ? null : 240
    retention_in_hours  = local.is_continuous ? null : 8
    storage_redundancy  = local.is_continuous ? null : "Local"
  }

  tags = local.common_tags
}

# Protected with the account: continuous backup and enable_delete_lock.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_cosmosdb_sql_database" "this" {
  name                = var.database_name
  resource_group_name = local.resource_group_name
  account_name        = azurerm_cosmosdb_account.this.name

  # Provisioned mode: shared autoscale throughput for all containers. Serverless: no throughput setting.
  dynamic "autoscale_settings" {
    for_each = local.is_serverless ? [] : [1]

    content {
      max_throughput = var.autoscale_max_throughput
    }
  }
}

# Protected with the account: continuous backup and enable_delete_lock.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_cosmosdb_sql_container" "this" {
  for_each = var.containers

  name                  = each.key
  resource_group_name   = local.resource_group_name
  account_name          = azurerm_cosmosdb_account.this.name
  database_name         = azurerm_cosmosdb_sql_database.this.name
  partition_key_paths   = each.value.partition_key_paths
  partition_key_kind    = length(each.value.partition_key_paths) > 1 ? "MultiHash" : "Hash"
  partition_key_version = 2
  default_ttl           = each.value.default_ttl

  indexing_policy {
    indexing_mode = "consistent"

    included_path {
      path = "/*"
    }

    excluded_path {
      path = "/\"_etag\"/?"
    }
  }

  dynamic "unique_key" {
    for_each = each.value.unique_key_paths

    content {
      paths = unique_key.value
    }
  }
}

# Data-plane RBAC (keys are off by default).
resource "azurerm_cosmosdb_sql_role_assignment" "data_contributor" {
  for_each = local.data_contributors

  resource_group_name = local.resource_group_name
  account_name        = azurerm_cosmosdb_account.this.name
  role_definition_id  = "${azurerm_cosmosdb_account.this.id}/sqlRoleDefinitions/${local.data_contributor_role_id}"
  principal_id        = each.value
  scope               = azurerm_cosmosdb_account.this.id
}

resource "azurerm_management_lock" "this" {
  count = var.enable_delete_lock ? 1 : 0

  name       = "lock-${azurerm_cosmosdb_account.this.name}"
  scope      = azurerm_cosmosdb_account.this.id
  lock_level = "CanNotDelete"
  notes      = "Protects the Cosmos DB account from deletion. Remove this lock before destroying."
}
