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
  description = "Default Azure region for the resource groups (each group can override it)."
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
  description = "Azure Resource Providers to register on plan/apply. Resource groups and locks (Microsoft.Resources, Microsoft.Authorization) are always registered, so none are needed."
  default     = []
}

# ---------------------------------------------------------------------------
# Resource groups
# ---------------------------------------------------------------------------
variable "resource_groups" {
  type = map(object({
    name     = optional(string)
    location = optional(string)
    lock     = optional(bool, false)
    tags     = optional(map(string), {})
  }))
  description = "Resource groups to create, keyed by a short role name. name defaults to \"rg-<project>-<environment>-<key>\", location to var.location. lock = true adds a CanNotDelete management lock."
  default = {
    network = {}
    app     = {}
  }

  validation {
    condition     = alltrue([for k in keys(var.resource_groups) : can(regex("^[a-z0-9][a-z0-9-]{0,30}$", k))])
    error_message = "resource_groups keys must be 1-31 lowercase letters, digits and hyphens."
  }

  validation {
    condition     = alltrue([for rg in values(var.resource_groups) : rg.name == null || can(regex("^[-\\w.()]{1,89}[-\\w()]$", rg.name))])
    error_message = "A resource group name must be 1-90 chars: letters, digits, underscores, hyphens, periods and parentheses, not ending in a period."
  }
}
