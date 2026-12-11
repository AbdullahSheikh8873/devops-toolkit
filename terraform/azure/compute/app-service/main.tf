locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}-${var.name}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  is_docker   = var.runtime.stack == "docker"
  use_acr     = local.is_docker && var.acr_id != null
  is_free_sku = var.sku_name == "F1"

  # Key Vault references are resolved by App Service with the app's managed identity.
  app_settings = merge(
    var.app_settings,
    { for k, uri in var.key_vault_references : k => "@Microsoft.KeyVault(SecretUri=${uri})" },
    local.is_docker ? { WEBSITES_ENABLE_APP_SERVICE_STORAGE = "false" } : {}
  )

  # Identities that need data-plane access (web app + optional slot).
  principals = merge(
    { app = azurerm_linux_web_app.this.identity[0].principal_id },
    var.enable_staging_slot ? { staging = azurerm_linux_web_app_slot.staging[0].identity[0].principal_id } : {}
  )
  principal_keys = concat(["app"], var.enable_staging_slot ? ["staging"] : [])
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${var.project}-${var.environment}-app")
  location = var.location
  tags     = local.common_tags
}

resource "azurerm_service_plan" "this" {
  #checkov:skip=CKV_AZURE_211:B1 is the cheapest plan with Always On; pick P0v3+ through sku_name for production.
  #checkov:skip=CKV_AZURE_212:One instance keeps the default cheap; set worker_count >= 2 for production.
  #checkov:skip=CKV_AZURE_225:Zone redundancy needs a Premium plan and 3+ instances (cost); out of scope for the default.
  name                = "asp-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  os_type             = "Linux"
  sku_name            = var.sku_name
  worker_count        = var.worker_count
  tags                = local.common_tags
}

resource "azurerm_linux_web_app" "this" {
  #checkov:skip=CKV_AZURE_13:App authentication (Easy Auth) depends on the application's identity provider; configure it per app.
  #checkov:skip=CKV_AZURE_17:Client certificates (mTLS) are app-specific and break normal browser access.
  #checkov:skip=CKV_AZURE_88:Azure Files storage mounts are not used by this template.
  #checkov:skip=CKV_AZURE_222:A public web app is the purpose of this template; restrict it with ip_restrictions or put Front Door in front.
  #checkov:skip=CKV_AZURE_16:Entra ID registration is covered by the managed identity (CKV_AZURE_71); Easy Auth is app-specific.
  #checkov:skip=CKV_AZURE_214:always_on is true on every SKU except F1, which does not support it; checkov cannot evaluate the expression.
  name                = "app-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  service_plan_id     = azurerm_service_plan.this.id

  https_only                                     = true
  client_affinity_enabled                        = false
  public_network_access_enabled                  = true
  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false
  virtual_network_subnet_id                      = var.virtual_network_subnet_id

  app_settings = local.app_settings

  site_config {
    always_on                         = !local.is_free_sku
    ftps_state                        = "Disabled"
    http2_enabled                     = true
    minimum_tls_version               = "1.2"
    scm_minimum_tls_version           = "1.2"
    remote_debugging_enabled          = false
    app_command_line                  = var.app_command_line
    health_check_path                 = var.health_check_path
    health_check_eviction_time_in_min = var.health_check_path == null ? null : 10
    vnet_route_all_enabled            = var.virtual_network_subnet_id != null

    container_registry_use_managed_identity = local.use_acr

    ip_restriction_default_action = length(var.ip_restrictions) > 0 ? "Deny" : "Allow"

    # Recycle the worker when it keeps returning 5xx (e.g. a hung process), at most every 5 minutes.
    dynamic "auto_heal_setting" {
      for_each = var.auto_heal_enabled ? [1] : []

      content {
        action {
          action_type                    = "Recycle"
          minimum_process_execution_time = "00:05:00"
        }

        trigger {
          status_code {
            status_code_range = "500-599"
            count             = 20
            interval          = "00:05:00"
          }
        }
      }
    }

    dynamic "ip_restriction" {
      for_each = var.ip_restrictions

      content {
        name        = ip_restriction.value.name
        priority    = ip_restriction.value.priority
        action      = "Allow"
        ip_address  = ip_restriction.value.ip_address
        service_tag = ip_restriction.value.service_tag
      }
    }

    application_stack {
      node_version        = var.runtime.stack == "node" ? var.runtime.version : null
      python_version      = var.runtime.stack == "python" ? var.runtime.version : null
      dotnet_version      = var.runtime.stack == "dotnet" ? var.runtime.version : null
      java_version        = var.runtime.stack == "java" ? var.runtime.version : null
      java_server         = var.runtime.stack == "java" ? var.runtime.java_server : null
      java_server_version = var.runtime.stack == "java" ? var.runtime.java_server_version : null
      php_version         = var.runtime.stack == "php" ? var.runtime.version : null
      go_version          = var.runtime.stack == "go" ? var.runtime.version : null
      docker_image_name   = local.is_docker ? var.runtime.docker_image_name : null
      docker_registry_url = local.is_docker ? var.runtime.docker_registry_url : null
    }
  }

  logs {
    detailed_error_messages = true
    failed_request_tracing  = true

    http_logs {
      file_system {
        retention_in_days = var.log_retention_days
        retention_in_mb   = 35
      }
    }
  }

  identity {
    type = "SystemAssigned"
  }

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Optional staging slot (Standard / Premium plans)
# ---------------------------------------------------------------------------
resource "azurerm_linux_web_app_slot" "staging" {
  count = var.enable_staging_slot ? 1 : 0

  name           = "staging"
  app_service_id = azurerm_linux_web_app.this.id

  https_only                                     = true
  client_affinity_enabled                        = false
  public_network_access_enabled                  = true
  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false
  virtual_network_subnet_id                      = var.virtual_network_subnet_id

  app_settings = local.app_settings

  site_config {
    always_on                         = true
    ftps_state                        = "Disabled"
    http2_enabled                     = true
    minimum_tls_version               = "1.2"
    scm_minimum_tls_version           = "1.2"
    remote_debugging_enabled          = false
    app_command_line                  = var.app_command_line
    health_check_path                 = var.health_check_path
    health_check_eviction_time_in_min = var.health_check_path == null ? null : 10
    vnet_route_all_enabled            = var.virtual_network_subnet_id != null

    container_registry_use_managed_identity = local.use_acr

    ip_restriction_default_action = length(var.ip_restrictions) > 0 ? "Deny" : "Allow"

    # Recycle the worker when it keeps returning 5xx (e.g. a hung process), at most every 5 minutes.
    dynamic "auto_heal_setting" {
      for_each = var.auto_heal_enabled ? [1] : []

      content {
        action {
          action_type                    = "Recycle"
          minimum_process_execution_time = "00:05:00"
        }

        trigger {
          status_code {
            status_code_range = "500-599"
            count             = 20
            interval          = "00:05:00"
          }
        }
      }
    }

    dynamic "ip_restriction" {
      for_each = var.ip_restrictions

      content {
        name        = ip_restriction.value.name
        priority    = ip_restriction.value.priority
        action      = "Allow"
        ip_address  = ip_restriction.value.ip_address
        service_tag = ip_restriction.value.service_tag
      }
    }

    application_stack {
      node_version        = var.runtime.stack == "node" ? var.runtime.version : null
      python_version      = var.runtime.stack == "python" ? var.runtime.version : null
      dotnet_version      = var.runtime.stack == "dotnet" ? var.runtime.version : null
      java_version        = var.runtime.stack == "java" ? var.runtime.version : null
      java_server         = var.runtime.stack == "java" ? var.runtime.java_server : null
      java_server_version = var.runtime.stack == "java" ? var.runtime.java_server_version : null
      php_version         = var.runtime.stack == "php" ? var.runtime.version : null
      go_version          = var.runtime.stack == "go" ? var.runtime.version : null
      docker_image_name   = local.is_docker ? var.runtime.docker_image_name : null
      docker_registry_url = local.is_docker ? var.runtime.docker_registry_url : null
    }
  }

  logs {
    detailed_error_messages = true
    failed_request_tracing  = true

    http_logs {
      file_system {
        retention_in_days = var.log_retention_days
        retention_in_mb   = 35
      }
    }
  }

  identity {
    type = "SystemAssigned"
  }

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Data-plane access for the managed identities
# ---------------------------------------------------------------------------
resource "azurerm_role_assignment" "key_vault_secrets_user" {
  for_each = var.key_vault_id == null ? toset([]) : toset(local.principal_keys)

  scope                = var.key_vault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = local.principals[each.key]
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "acr_pull" {
  for_each = local.use_acr ? toset(local.principal_keys) : toset([])

  scope                = var.acr_id
  role_definition_name = "AcrPull"
  principal_id         = local.principals[each.key]
  principal_type       = "ServicePrincipal"
}
