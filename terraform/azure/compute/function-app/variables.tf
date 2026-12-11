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
  description = "Azure region of the function app (Flex Consumption is not available in every region: az functionapp list-flexconsumption-locations)."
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
  default = [
    "Microsoft.Web",
    "Microsoft.Storage",
    "Microsoft.Insights",
    "Microsoft.OperationalInsights",
    "Microsoft.ManagedIdentity",
  ]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-func\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Function app
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Role of the function app, used in names: func-<project>-<environment>-<name> (globally unique hostname)."
  default     = "api"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,20}$", var.name))
    error_message = "name must be 1-21 lowercase letters, digits and hyphens."
  }
}

variable "plan_type" {
  type        = string
  description = "FlexConsumption (recommended: serverless, identity-based storage, VNet support) or Consumption (classic Linux Y1 plan, announced for retirement; needs storage account keys)."
  default     = "FlexConsumption"

  validation {
    condition     = contains(["FlexConsumption", "Consumption"], var.plan_type)
    error_message = "plan_type must be FlexConsumption or Consumption."
  }
}

variable "python_version" {
  type        = string
  description = "Python version of the Functions runtime."
  default     = "3.12"

  validation {
    condition     = contains(["3.10", "3.11", "3.12", "3.13"], var.python_version)
    error_message = "python_version must be 3.10, 3.11, 3.12 or 3.13."
  }
}

variable "instance_memory_in_mb" {
  type        = number
  description = "Flex Consumption instance memory (512, 2048 or 4096 MB)."
  default     = 2048

  validation {
    condition     = contains([512, 2048, 4096], var.instance_memory_in_mb)
    error_message = "instance_memory_in_mb must be 512, 2048 or 4096."
  }
}

variable "maximum_instance_count" {
  type        = number
  description = "Flex Consumption scale-out limit (40-1000). Caps the bill during traffic spikes."
  default     = 40

  validation {
    condition     = var.maximum_instance_count >= 40 && var.maximum_instance_count <= 1000
    error_message = "maximum_instance_count must be between 40 and 1000."
  }
}

variable "app_settings" {
  type        = map(string)
  description = "Extra app settings (environment variables). No secrets: use Key Vault references (@Microsoft.KeyVault(SecretUri=...))."
  default     = {}
}

variable "log_analytics_workspace_id" {
  type        = string
  description = "Existing Log Analytics workspace for Application Insights (e.g. from monitoring/log-analytics-monitor). Null = create a small workspace in this folder."
  default     = null
}

variable "log_retention_days" {
  type        = number
  description = "Retention of the Log Analytics workspace created here (30 days is included in the price)."
  default     = 30

  validation {
    condition     = var.log_retention_days >= 30 && var.log_retention_days <= 730
    error_message = "log_retention_days must be between 30 and 730."
  }
}

variable "virtual_network_subnet_id" {
  type        = string
  description = "Flex Consumption only: subnet delegated to Microsoft.App/environments for outbound VNet integration. Null = no VNet integration."
  default     = null

  validation {
    condition     = var.virtual_network_subnet_id == null || var.plan_type == "FlexConsumption"
    error_message = "VNet integration is only supported here with plan_type = FlexConsumption."
  }
}
