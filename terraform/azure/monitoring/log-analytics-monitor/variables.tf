# ---------------------------------------------------------------------------
# Standard variables (CONVENTIONS.md 2.4)
# ---------------------------------------------------------------------------
variable "project" {
  type        = string
  description = "Short project name, used as the prefix of every resource name."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.project))
    error_message = "project must be 2-21 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "environment" {
  type        = string
  description = "Deployment environment."
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "owner" {
  type        = string
  description = "Team or person responsible for these resources (used in tags)."
}

variable "location" {
  type        = string
  description = "Azure region of the workspace, Application Insights and alerts."
  default     = "eastus"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.location))
    error_message = "location must be an Azure region name without spaces, e.g. eastus or westeurope."
  }
}

variable "tags" {
  type        = map(string)
  description = "Extra tags merged into the default tags."
  default     = {}
}

# ---------------------------------------------------------------------------
# Provider (azurerm 5.x)
# ---------------------------------------------------------------------------
variable "subscription_id" {
  type        = string
  description = "Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription."
  default     = null
}

variable "resource_providers_to_register" {
  type        = list(string)
  description = "Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission."
  default     = ["Microsoft.OperationalInsights", "Microsoft.Insights"]
}

# ---------------------------------------------------------------------------
# Resource group
# ---------------------------------------------------------------------------
variable "create_resource_group" {
  type        = bool
  description = "Create a new resource group for this folder instead of using an existing one."
  default     = false
}

variable "resource_group_name" {
  type        = string
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-monitor\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Log Analytics workspace
# ---------------------------------------------------------------------------
variable "retention_in_days" {
  type        = number
  description = "Days to keep data in the workspace (30-730). The first 31 days are free on PerGB2018; longer retention is billed per GB per month."
  default     = 30

  validation {
    condition     = var.retention_in_days >= 30 && var.retention_in_days <= 730
    error_message = "retention_in_days must be between 30 and 730."
  }
}

variable "daily_quota_gb" {
  type        = number
  description = "Daily ingestion cap in GB; ingestion stops for the rest of the day when reached. -1 = no cap."
  default     = -1

  validation {
    condition     = var.daily_quota_gb == -1 || var.daily_quota_gb >= 0.023
    error_message = "daily_quota_gb must be -1 (no cap) or at least 0.023."
  }
}

variable "workspace_local_authentication_enabled" {
  type        = bool
  description = "Allow shared-key ingestion into the workspace. Container Apps environments (compute/container-apps) and legacy agents need it; set false when only Azure Monitor Agent / diagnostic settings write here."
  default     = true
}

# ---------------------------------------------------------------------------
# Application Insights
# ---------------------------------------------------------------------------
variable "create_application_insights" {
  type        = bool
  description = "Create a workspace-based Application Insights component."
  default     = true
}

variable "application_insights_type" {
  type        = string
  description = "Application Insights application type: web, java, Node.JS, other, ios, MobileCenter, phone, store."
  default     = "web"

  validation {
    condition     = contains(["web", "java", "Node.JS", "other", "ios", "MobileCenter", "phone", "store"], var.application_insights_type)
    error_message = "application_insights_type must be web, java, Node.JS, other, ios, MobileCenter, phone or store."
  }
}

variable "application_insights_local_authentication_enabled" {
  type        = bool
  description = "Accept telemetry sent with only the connection string (instrumentation key). Set false to require Entra ID auth (Monitoring Metrics Publisher role) in the SDK."
  default     = true
}

# ---------------------------------------------------------------------------
# Alerts
# ---------------------------------------------------------------------------
variable "alert_email_addresses" {
  type        = list(string)
  description = "Email addresses that receive every alert of this folder (action group email receivers). Empty = alerts fire with no notification."
  default     = []

  validation {
    condition     = alltrue([for e in var.alert_email_addresses : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", e))])
    error_message = "Every alert_email_addresses entry must be an email address."
  }
}

variable "alert_window_size" {
  type        = string
  description = "Metric alert evaluation window (ISO 8601): PT1M, PT5M, PT15M, PT30M, PT1H."
  default     = "PT5M"

  validation {
    condition     = contains(["PT1M", "PT5M", "PT15M", "PT30M", "PT1H"], var.alert_window_size)
    error_message = "alert_window_size must be PT1M, PT5M, PT15M, PT30M or PT1H."
  }
}

variable "vm_ids" {
  type        = list(string)
  description = "Resource IDs of virtual machines that get a CPU alert (for example the vm_id output of compute/virtual-machine). VM names must be unique in the list."
  default     = []

  validation {
    condition     = alltrue([for id in var.vm_ids : can(regex("(?i)/providers/Microsoft.Compute/virtualMachines/[^/]+$", id))])
    error_message = "vm_ids entries must be virtual machine resource IDs."
  }
}

variable "vm_cpu_threshold_percent" {
  type        = number
  description = "VM CPU alert threshold (average percent over alert_window_size)."
  default     = 80

  validation {
    condition     = var.vm_cpu_threshold_percent > 0 && var.vm_cpu_threshold_percent <= 100
    error_message = "vm_cpu_threshold_percent must be between 1 and 100."
  }
}

variable "app_service_ids" {
  type        = list(string)
  description = "Resource IDs of App Service / Function apps that get an HTTP 5xx alert (for example the web_app_id output of compute/app-service). App names must be unique in the list."
  default     = []

  validation {
    condition     = alltrue([for id in var.app_service_ids : can(regex("(?i)/providers/Microsoft.Web/sites/[^/]+$", id))])
    error_message = "app_service_ids entries must be Microsoft.Web/sites resource IDs."
  }
}

variable "app_service_5xx_threshold" {
  type        = number
  description = "HTTP 5xx alert threshold (total responses over alert_window_size)."
  default     = 10
}

variable "enable_activity_log_alerts" {
  type        = bool
  description = "Create the subscription-level activity log alerts (role assignment written, service health). Free."
  default     = true
}

# ---------------------------------------------------------------------------
# Diagnostic setting example
# ---------------------------------------------------------------------------
variable "diagnostic_target_resource_id" {
  type        = string
  description = "Resource ID whose logs and metrics are sent to the workspace (for example a Key Vault, SQL database or App Service). null = no diagnostic setting."
  default     = null
}

variable "diagnostic_log_category_groups" {
  type        = list(string)
  description = "Log category groups for the diagnostic setting: allLogs or audit. Empty for resources without logs."
  default     = ["allLogs"]

  validation {
    condition     = alltrue([for g in var.diagnostic_log_category_groups : contains(["allLogs", "audit"], g)])
    error_message = "diagnostic_log_category_groups entries must be allLogs or audit."
  }
}

variable "diagnostic_metric_categories" {
  type        = list(string)
  description = "Metric categories for the diagnostic setting, usually [\"AllMetrics\"]. Empty for resources without platform metrics."
  default     = ["AllMetrics"]
}
