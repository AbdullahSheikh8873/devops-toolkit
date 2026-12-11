locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}-${var.name}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name
  flex                = var.plan_type == "FlexConsumption"

  # "st" + up to 14 project/name chars + "fn" + 4 random chars <= 24 chars.
  storage_account_name = "st${substr(replace("${var.project}${var.name}", "-", ""), 0, 14)}fn${random_string.suffix.result}"

  log_analytics_workspace_id = coalesce(var.log_analytics_workspace_id, try(azurerm_log_analytics_workspace.this[0].id, null))

  # Application Insights with local auth disabled: telemetry is sent with an Entra ID token of the app identity.
  app_settings = merge(var.app_settings, {
    APPLICATIONINSIGHTS_AUTHENTICATION_STRING = "ClientId=${azurerm_user_assigned_identity.func.client_id};Authorization=AAD"
  })

  function_app_id       = local.flex ? azurerm_function_app_flex_consumption.this[0].id : azurerm_linux_function_app.this[0].id
  function_app_hostname = local.flex ? azurerm_function_app_flex_consumption.this[0].default_hostname : azurerm_linux_function_app.this[0].default_hostname
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${var.project}-${var.environment}-func")
  location = var.location
  tags     = local.common_tags
}

resource "random_string" "suffix" {
  length  = 4
  lower   = true
  upper   = false
  numeric = true
  special = false
}

# User-assigned identity: its roles exist before the app starts, so the first cold start already works.
resource "azurerm_user_assigned_identity" "func" {
  name                = "id-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  tags                = local.common_tags
}

# ---------------------------------------------------------------------------
# Storage account (Functions host state; Flex: deployment package container)
# ---------------------------------------------------------------------------
# Holds only Functions host state and the deployment package, both recreated by a redeploy.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_storage_account" "func" {
  #checkov:skip=CKV_AZURE_206:LRS is enough for Functions host state and deployment packages; it is recreated on redeploy.
  #checkov:skip=CKV2_AZURE_1:Platform-managed keys encrypt at rest; customer-managed keys need a Key Vault, out of scope here.
  #checkov:skip=CKV2_AZURE_33:Private endpoints need VNet integration + private DNS; use virtual_network_subnet_id and add them for production.
  #checkov:skip=CKV_AZURE_59:The Functions platform reaches the account over its public endpoint unless private endpoints are added.
  #checkov:skip=CKV_AZURE_35:Network rules that deny by default break the Functions host without private endpoints.
  #checkov:skip=CKV_AZURE_33:Queue logging needs a diagnostic setting to a workspace; Functions host queues hold no user data.
  #checkov:skip=CKV2_AZURE_40:Shared keys are only enabled for plan_type = Consumption, which cannot run without them (content file share).
  #checkov:skip=CKV2_AZURE_41:No SAS tokens are issued by this template.
  #checkov:skip=CKV2_AZURE_38:Soft delete is not useful for transient Functions host data.
  name                     = local.storage_account_name
  resource_group_name      = local.resource_group_name
  location                 = var.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = "LRS"

  min_tls_version                  = "TLS1_2"
  https_traffic_only_enabled       = true
  allow_nested_items_to_be_public  = false
  local_user_enabled               = false
  cross_tenant_replication_enabled = false

  # Flex Consumption uses the managed identity; the classic Consumption plan still needs a key for its file share.
  shared_access_key_enabled       = !local.flex
  default_to_oauth_authentication = local.flex

  tags = local.common_tags
}

# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_storage_container" "deployment" {
  #checkov:skip=CKV2_AZURE_21:Blob read logging needs a diagnostic setting; the container only holds deployment packages.
  count = local.flex ? 1 : 0

  name                  = "app-package"
  storage_account_id    = azurerm_storage_account.func.id
  container_access_type = "private"
}

resource "azurerm_role_assignment" "storage_blob_owner" {
  scope                = azurerm_storage_account.func.id
  role_definition_name = "Storage Blob Data Owner"
  principal_id         = azurerm_user_assigned_identity.func.principal_id
  principal_type       = "ServicePrincipal"
}

# The Functions host uses queues and tables for triggers, timers and leases.
resource "azurerm_role_assignment" "storage_queue_contributor" {
  scope                = azurerm_storage_account.func.id
  role_definition_name = "Storage Queue Data Contributor"
  principal_id         = azurerm_user_assigned_identity.func.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "storage_table_contributor" {
  scope                = azurerm_storage_account.func.id
  role_definition_name = "Storage Table Data Contributor"
  principal_id         = azurerm_user_assigned_identity.func.principal_id
  principal_type       = "ServicePrincipal"
}

# ---------------------------------------------------------------------------
# Monitoring: Log Analytics (optional) + workspace-based Application Insights
# ---------------------------------------------------------------------------
resource "azurerm_log_analytics_workspace" "this" {
  count = var.log_analytics_workspace_id == null ? 1 : 0

  name                = "log-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_days
  # Small safety net against runaway logging costs (GB/day).
  daily_quota_gb = 1
  tags           = local.common_tags
}

resource "azurerm_application_insights" "this" {
  name                         = "appi-${local.name_suffix}"
  resource_group_name          = local.resource_group_name
  location                     = var.location
  application_type             = "web"
  workspace_id                 = local.log_analytics_workspace_id
  local_authentication_enabled = false
  tags                         = local.common_tags
}

resource "azurerm_role_assignment" "monitoring_metrics_publisher" {
  scope                = azurerm_application_insights.this.id
  role_definition_name = "Monitoring Metrics Publisher"
  principal_id         = azurerm_user_assigned_identity.func.principal_id
  principal_type       = "ServicePrincipal"
}

# ---------------------------------------------------------------------------
# Plan + function app: Flex Consumption (default)
# ---------------------------------------------------------------------------
resource "azurerm_service_plan" "this" {
  #checkov:skip=CKV_AZURE_211:Serverless plans (FC1 / Y1) are the point of this template.
  #checkov:skip=CKV_AZURE_212:Serverless plans scale instances automatically.
  #checkov:skip=CKV_AZURE_225:Zone redundancy is not offered for the serverless default; available on Flex Consumption in some regions.
  name                = "asp-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  os_type             = "Linux"
  sku_name            = local.flex ? "FC1" : "Y1"
  tags                = local.common_tags
}

resource "azurerm_function_app_flex_consumption" "this" {
  count = local.flex ? 1 : 0

  name                = "func-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  service_plan_id     = azurerm_service_plan.this.id

  runtime_name           = "python"
  runtime_version        = var.python_version
  instance_memory_in_mb  = var.instance_memory_in_mb
  maximum_instance_count = var.maximum_instance_count

  storage_container_type            = "blobContainer"
  storage_container_endpoint        = "${azurerm_storage_account.func.primary_blob_endpoint}${azurerm_storage_container.deployment[0].name}"
  storage_authentication_type       = "UserAssignedIdentity"
  storage_user_assigned_identity_id = azurerm_user_assigned_identity.func.id

  https_only                                     = true
  public_network_access_enabled                  = true
  webdeploy_publish_basic_authentication_enabled = false
  virtual_network_subnet_id                      = var.virtual_network_subnet_id

  app_settings = local.app_settings

  site_config {
    minimum_tls_version                    = "1.2"
    scm_minimum_tls_version                = "1.2"
    http2_enabled                          = true
    remote_debugging_enabled               = false
    application_insights_connection_string = azurerm_application_insights.this.connection_string
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.func.id]
  }

  tags = local.common_tags

  depends_on = [
    azurerm_role_assignment.storage_blob_owner,
    azurerm_role_assignment.monitoring_metrics_publisher,
  ]
}

# ---------------------------------------------------------------------------
# Function app on the classic Consumption plan (plan_type = "Consumption")
# ---------------------------------------------------------------------------
resource "azurerm_linux_function_app" "this" {
  #checkov:skip=CKV_AZURE_221:An HTTP API reachable from the internet is the purpose of the sample.
  #checkov:skip=CKV_AZURE_70:https_only is set to true; the check does not resolve it for Function Apps on this provider version.
  count = local.flex ? 0 : 1

  name                = "func-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  service_plan_id     = azurerm_service_plan.this.id

  storage_account_name        = azurerm_storage_account.func.name
  storage_account_access_key  = azurerm_storage_account.func.primary_access_key
  functions_extension_version = "~4"

  https_only                                     = true
  public_network_access_enabled                  = true
  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false

  app_settings = local.app_settings

  site_config {
    minimum_tls_version                    = "1.2"
    scm_minimum_tls_version                = "1.2"
    ftps_state                             = "Disabled"
    http2_enabled                          = true
    remote_debugging_enabled               = false
    application_insights_connection_string = azurerm_application_insights.this.connection_string

    application_stack {
      python_version = var.python_version
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.func.id]
  }

  key_vault_reference_identity_id = azurerm_user_assigned_identity.func.id

  tags = local.common_tags

  depends_on = [azurerm_role_assignment.monitoring_metrics_publisher]
}
