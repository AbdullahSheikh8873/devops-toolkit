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

  # "st" + up to 18 chars of project+environment + 4 random chars = max 24, the Azure limit.
  storage_account_name = coalesce(
    var.storage_account_name,
    "st${substr(replace(local.name_suffix, "-", ""), 0, 18)}${random_string.suffix.result}"
  )

  blob_data_contributors = merge(
    { for id in var.blob_data_contributor_principal_ids : id => id },
    var.grant_current_principal_access ? { current = data.azurerm_client_config.current.object_id } : {}
  )

  lifecycle_enabled = anytrue([
    var.lifecycle_tier_to_cool_after_days != null,
    var.lifecycle_tier_to_cold_after_days != null,
    var.lifecycle_delete_after_days != null,
  ])
}

# Storage account names are global: a short random suffix avoids collisions.
resource "random_string" "suffix" {
  length  = 4
  lower   = true
  upper   = false
  numeric = true
  special = false
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-storage")
  location = var.location
  tags     = local.common_tags
}

# prevent_destroy cannot be a variable; deletion is guarded by enable_delete_lock (CONVENTIONS.md 2.7).
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_storage_account" "this" {
  #checkov:skip=CKV_AZURE_206:LRS is the cheapest working default; set account_replication_type = "ZRS"/"GZRS" for production.
  #checkov:skip=CKV2_AZURE_1:Platform-managed keys (plus infrastructure encryption) encrypt at rest; a customer-managed key needs a Key Vault key and identity, out of scope for the default.
  #checkov:skip=CKV_AZURE_59:The public endpoint stays reachable for allowed_ip_ranges / subnets only (default action Deny); set public_network_access_enabled = false with the private endpoint.
  #checkov:skip=CKV_AZURE_33:Queue logging moved out of the account resource in azurerm 5.x (azurerm_storage_account_queue_properties); queues are not used by this template.
  name                     = local.storage_account_name
  resource_group_name      = local.resource_group_name
  location                 = var.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = var.account_replication_type
  access_tier              = var.access_tier

  min_tls_version                   = "TLS1_2"
  https_traffic_only_enabled        = true
  allow_nested_items_to_be_public   = false # the 5.x default, explicit for readers and scanners
  cross_tenant_replication_enabled  = false
  infrastructure_encryption_enabled = true
  local_user_enabled                = false
  sftp_enabled                      = false

  # Entra ID (RBAC) only unless shared keys are explicitly needed (e.g. legacy tools, SMB file shares).
  shared_access_key_enabled       = var.shared_access_key_enabled
  default_to_oauth_authentication = true

  public_network_access = var.public_network_access_enabled ? "Enabled" : "Disabled"

  # Deny by default: only the listed IPs, subnets and trusted Azure services reach the data plane.
  # Terraform itself only talks to the management plane (containers use storage_account_id in 5.x).
  network_rules {
    default_action             = "Deny"
    ip_rules                   = [for ip in var.allowed_ip_ranges : trimsuffix(ip, "/32")]
    virtual_network_subnet_ids = var.allowed_subnet_ids
    bypass                     = ["AzureServices", "Logging", "Metrics"]
  }

  blob_properties {
    versioning_enabled       = true
    change_feed_enabled      = var.change_feed_enabled
    last_access_time_enabled = true

    delete_retention_policy {
      days = var.blob_soft_delete_retention_days
    }

    container_delete_retention_policy {
      days = var.container_soft_delete_retention_days
    }
  }

  # User-delegation / service SAS tokens should be short-lived.
  sas_policy {
    expiration_period = var.sas_expiration_period
    expiration_action = "Log"
  }

  tags = local.common_tags
}

# Protected by soft delete, versioning and the optional account lock.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_storage_container" "this" {
  #checkov:skip=CKV2_AZURE_21:Blob read logging is enabled through the diagnostic setting when log_analytics_workspace_id is set (pay per GB); checkov cannot link it to the container.
  for_each = toset(var.containers)

  name                  = each.value
  storage_account_id    = azurerm_storage_account.this.id
  container_access_type = "private"
}

resource "azurerm_storage_management_policy" "this" {
  storage_account_id = azurerm_storage_account.this.id

  # Old versions and snapshots pile up with versioning on: expire them.
  rule {
    name    = "expire-noncurrent-versions"
    enabled = true

    filters {
      blob_types = ["blockBlob"]
    }

    actions {
      version {
        delete_after_days_since_creation = var.noncurrent_version_expiration_days
      }

      snapshot {
        delete_after_days_since_creation_greater_than = var.noncurrent_version_expiration_days
      }
    }
  }

  dynamic "rule" {
    for_each = local.lifecycle_enabled ? [1] : []

    content {
      name    = "tier-and-expire-current-blobs"
      enabled = true

      filters {
        blob_types   = ["blockBlob"]
        prefix_match = var.lifecycle_prefix_match
      }

      actions {
        base_blob {
          tier_to_cool_after_days_since_last_access_time_greater_than = var.lifecycle_tier_to_cool_after_days
          tier_to_cold_after_days_since_last_access_time_greater_than = var.lifecycle_tier_to_cold_after_days
          delete_after_days_since_modification_greater_than           = var.lifecycle_delete_after_days
        }
      }
    }
  }
}

# ---------------------------------------------------------------------------
# Data-plane access (shared keys are off by default, so RBAC is the way in)
# ---------------------------------------------------------------------------
resource "azurerm_role_assignment" "blob_data_contributor" {
  for_each = local.blob_data_contributors

  scope                = azurerm_storage_account.this.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = each.value
}

resource "azurerm_management_lock" "this" {
  count = var.enable_delete_lock ? 1 : 0

  name       = "lock-${azurerm_storage_account.this.name}"
  scope      = azurerm_storage_account.this.id
  lock_level = "CanNotDelete"
  notes      = "Protects the storage account from deletion. Remove this lock before destroying."
}

# ---------------------------------------------------------------------------
# Optional private endpoint (blob)
# ---------------------------------------------------------------------------
resource "azurerm_private_endpoint" "blob" {
  count = var.enable_private_endpoint ? 1 : 0

  name                          = "pe-${azurerm_storage_account.this.name}-blob"
  resource_group_name           = local.resource_group_name
  location                      = var.location
  subnet_id                     = var.private_endpoint_subnet_id
  custom_network_interface_name = "nic-pe-${azurerm_storage_account.this.name}-blob"
  tags                          = local.common_tags

  private_service_connection {
    name                           = "psc-blob"
    private_connection_resource_id = azurerm_storage_account.this.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  dynamic "private_dns_zone_group" {
    for_each = length(var.private_dns_zone_ids) > 0 ? [1] : []

    content {
      name                 = "default"
      private_dns_zone_ids = var.private_dns_zone_ids
    }
  }
}

# ---------------------------------------------------------------------------
# Optional diagnostic logs (blob reads/writes/deletes) to Log Analytics
# ---------------------------------------------------------------------------
resource "azurerm_monitor_diagnostic_setting" "blob" {
  count = var.log_analytics_workspace_id != null ? 1 : 0

  name                       = "diag-blob-to-law"
  target_resource_id         = "${azurerm_storage_account.this.id}/blobServices/default"
  log_analytics_workspace_id = var.log_analytics_workspace_id

  dynamic "enabled_log" {
    for_each = toset(["StorageRead", "StorageWrite", "StorageDelete"])

    content {
      category = enabled_log.value
    }
  }

  enabled_metric {
    category = "Transaction"
  }
}
