data "azurerm_client_config" "current" {}

locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  resource_group_name = coalesce(var.resource_group_name, "rg-${var.project}-tfstate")

  # "st" + up to 11 project chars + "tfstate" + 4 random chars = max 24 chars, the Azure limit.
  storage_account_name = coalesce(
    var.storage_account_name,
    "st${substr(replace(var.project, "-", ""), 0, 11)}tfstate${random_string.suffix.result}"
  )

  state_contributors = merge(
    { for id in var.state_contributor_principal_ids : id => id },
    var.grant_current_principal_access ? { current = data.azurerm_client_config.current.object_id } : {}
  )
}

# Storage account names are global: a short random suffix avoids collisions.
resource "random_string" "suffix" {
  length  = 4
  lower   = true
  upper   = false
  numeric = true
  special = false
}

resource "azurerm_resource_group" "state" {
  name     = local.resource_group_name
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# State storage account
# ---------------------------------------------------------------------------
# prevent_destroy cannot be a variable; deletion is guarded by enable_delete_lock (CanNotDelete) instead (CONVENTIONS.md 2.7).
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_storage_account" "state" {
  #checkov:skip=CKV_AZURE_206:LRS is the cheapest working default; set account_replication_type = "ZRS"/"GZRS" for production.
  #checkov:skip=CKV2_AZURE_1:Platform-managed keys encrypt state at rest; a customer-managed key needs a Key Vault, out of scope for the bootstrap.
  #checkov:skip=CKV2_AZURE_33:A private endpoint needs a VNet and private DNS before any other folder exists; restrict access with allowed_ip_ranges instead.
  #checkov:skip=CKV_AZURE_59:Public endpoint is needed to run Terraform from a laptop or hosted CI; shared keys are off and allowed_ip_ranges can restrict it.
  #checkov:skip=CKV_AZURE_35:Default network action is Deny as soon as allowed_ip_ranges is set; Allow by default so the folder works without knowing your IP.
  #checkov:skip=CKV_AZURE_33:Queue service is not used by the state account.
  name                     = local.storage_account_name
  resource_group_name      = azurerm_resource_group.state.name
  location                 = azurerm_resource_group.state.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = var.account_replication_type
  access_tier              = "Hot"

  min_tls_version                   = "TLS1_2"
  https_traffic_only_enabled        = true
  allow_nested_items_to_be_public   = false
  cross_tenant_replication_enabled  = false
  infrastructure_encryption_enabled = true
  local_user_enabled                = false
  sftp_enabled                      = false

  # Entra ID only: the backend uses use_azuread_auth = true, so account keys are never needed.
  shared_access_key_enabled       = false
  default_to_oauth_authentication = true

  public_network_access = "Enabled"

  network_rules {
    default_action = length(var.allowed_ip_ranges) > 0 ? "Deny" : "Allow"
    ip_rules       = [for ip in var.allowed_ip_ranges : trimsuffix(ip, "/32")]
    bypass         = ["AzureServices"]
  }

  blob_properties {
    versioning_enabled = true

    delete_retention_policy {
      days = var.blob_soft_delete_retention_days
    }

    container_delete_retention_policy {
      days = var.container_soft_delete_retention_days
    }
  }

  # User-delegation SAS tokens (the only SAS possible without shared keys) expire within a day.
  sas_policy {
    expiration_period = "01.00:00:00"
    expiration_action = "Log"
  }

  tags = local.common_tags
}

# Protected by blob versioning, container soft delete and the account lock (enable_delete_lock).
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_storage_container" "state" {
  #checkov:skip=CKV2_AZURE_21:Blob read logging needs a Log Analytics workspace, which does not exist yet at bootstrap time.
  name                  = var.container_name
  storage_account_id    = azurerm_storage_account.state.id
  container_access_type = "private"
}

resource "azurerm_storage_management_policy" "state" {
  storage_account_id = azurerm_storage_account.state.id

  rule {
    name    = "expire-old-state-versions"
    enabled = true

    filters {
      blob_types = ["blockBlob"]
    }

    actions {
      version {
        delete_after_days_since_creation = var.noncurrent_version_expiration_days
      }
    }
  }
}

# ---------------------------------------------------------------------------
# Data-plane access (shared keys are disabled, so RBAC is the only way in)
# ---------------------------------------------------------------------------
resource "azurerm_role_assignment" "state_contributor" {
  for_each = local.state_contributors

  scope                = azurerm_storage_account.state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = each.value
}

resource "azurerm_management_lock" "state" {
  count = var.enable_delete_lock ? 1 : 0

  name       = "lock-${azurerm_storage_account.state.name}"
  scope      = azurerm_storage_account.state.id
  lock_level = "CanNotDelete"
  notes      = "Holds Terraform state for every other folder. Remove this lock before destroying."
}
