data "azurerm_subscription" "current" {}

locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  # Action group short names are at most 12 characters (shown in SMS / email subjects).
  action_group_short_name = substr(replace(local.name_suffix, "-", ""), 0, 12)

  vm_alerts  = { for id in var.vm_ids : basename(id) => id }
  app_alerts = { for id in var.app_service_ids : basename(id) => id }
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-monitor")
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# Log Analytics workspace + workspace-based Application Insights
# ---------------------------------------------------------------------------
resource "azurerm_log_analytics_workspace" "this" {
  name                         = "log-${local.name_suffix}"
  resource_group_name          = local.resource_group_name
  location                     = var.location
  sku                          = "PerGB2018"
  retention_in_days            = var.retention_in_days
  daily_quota_gb               = var.daily_quota_gb
  local_authentication_enabled = var.workspace_local_authentication_enabled
  tags                         = local.common_tags
}

resource "azurerm_application_insights" "this" {
  count = var.create_application_insights ? 1 : 0

  name                         = "appi-${local.name_suffix}"
  resource_group_name          = local.resource_group_name
  location                     = var.location
  workspace_id                 = azurerm_log_analytics_workspace.this.id
  application_type             = var.application_insights_type
  local_authentication_enabled = var.application_insights_local_authentication_enabled
  tags                         = local.common_tags
}

# ---------------------------------------------------------------------------
# Action group (email)
# ---------------------------------------------------------------------------
resource "azurerm_monitor_action_group" "this" {
  name                = "ag-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  short_name          = local.action_group_short_name
  location            = "global"

  dynamic "email_receiver" {
    for_each = toset(var.alert_email_addresses)
    content {
      name                    = "email-${index(var.alert_email_addresses, email_receiver.value)}"
      email_address           = email_receiver.value
      use_common_alert_schema = true
    }
  }

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Metric alerts
# ---------------------------------------------------------------------------
resource "azurerm_monitor_metric_alert" "vm_cpu" {
  for_each = local.vm_alerts

  name                = "alert-${each.key}-cpu"
  resource_group_name = local.resource_group_name
  scopes              = [each.value]
  description         = "Average CPU of ${each.key} above ${var.vm_cpu_threshold_percent}% for ${var.alert_window_size}."
  severity            = 2
  frequency           = "PT1M"
  window_size         = var.alert_window_size

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachines"
    metric_name      = "Percentage CPU"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = var.vm_cpu_threshold_percent
  }

  action {
    action_group_id = azurerm_monitor_action_group.this.id
  }

  tags = local.common_tags
}

resource "azurerm_monitor_metric_alert" "app_5xx" {
  for_each = local.app_alerts

  name                = "alert-${each.key}-http5xx"
  resource_group_name = local.resource_group_name
  scopes              = [each.value]
  description         = "More than ${var.app_service_5xx_threshold} HTTP 5xx responses from ${each.key} in ${var.alert_window_size}."
  severity            = 1
  frequency           = "PT1M"
  window_size         = var.alert_window_size

  criteria {
    metric_namespace = "Microsoft.Web/sites"
    metric_name      = "Http5xx"
    aggregation      = "Total"
    operator         = "GreaterThan"
    threshold        = var.app_service_5xx_threshold
  }

  action {
    action_group_id = azurerm_monitor_action_group.this.id
  }

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Activity log alerts (subscription scope, free)
# ---------------------------------------------------------------------------
# Example: anyone grants an Azure role in the subscription.
resource "azurerm_monitor_activity_log_alert" "role_assignment" {
  count = var.enable_activity_log_alerts ? 1 : 0

  name                = "alert-${local.name_suffix}-role-assignment"
  resource_group_name = local.resource_group_name
  location            = "global"
  scopes              = [data.azurerm_subscription.current.id]
  description         = "A role assignment was created or changed in the subscription."

  criteria {
    category       = "Administrative"
    operation_name = "Microsoft.Authorization/roleAssignments/write"
    statuses       = ["Succeeded"]
  }

  action {
    action_group_id = azurerm_monitor_action_group.this.id
  }

  tags = local.common_tags
}

# Azure service incidents and planned maintenance in the workspace region.
resource "azurerm_monitor_activity_log_alert" "service_health" {
  count = var.enable_activity_log_alerts ? 1 : 0

  name                = "alert-${local.name_suffix}-service-health"
  resource_group_name = local.resource_group_name
  location            = "global"
  scopes              = [data.azurerm_subscription.current.id]
  description         = "Azure service health incident or maintenance affecting ${var.location}."

  criteria {
    category = "ServiceHealth"

    service_health {
      events    = ["Incident", "Maintenance", "Security"]
      locations = ["Global", var.location]
    }
  }

  action {
    action_group_id = azurerm_monitor_action_group.this.id
  }

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Diagnostic setting example: send a resource's logs and metrics here
# ---------------------------------------------------------------------------
resource "azurerm_monitor_diagnostic_setting" "example" {
  count = var.diagnostic_target_resource_id != null ? 1 : 0

  name                       = "diag-to-${azurerm_log_analytics_workspace.this.name}"
  target_resource_id         = var.diagnostic_target_resource_id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id

  dynamic "enabled_log" {
    for_each = toset(var.diagnostic_log_category_groups)
    content {
      category_group = enabled_log.value
    }
  }

  dynamic "enabled_metric" {
    for_each = toset(var.diagnostic_metric_categories)
    content {
      category = enabled_metric.value
    }
  }
}
