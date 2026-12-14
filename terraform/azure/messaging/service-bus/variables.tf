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
  description = "Azure region of the Service Bus namespace."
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
  default     = ["Microsoft.ServiceBus"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-sb\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Namespace
# ---------------------------------------------------------------------------
variable "sku" {
  type        = string
  description = "Namespace tier: Basic (queues only), Standard (queues + topics, the default), Premium (dedicated capacity, VNet, CMK, large messages)."
  default     = "Standard"

  validation {
    condition     = contains(["Basic", "Standard", "Premium"], var.sku)
    error_message = "sku must be Basic, Standard or Premium."
  }

  validation {
    condition     = var.sku != "Basic" || length(var.topics) == 0
    error_message = "Topics need the Standard or Premium tier."
  }
}

variable "premium_messaging_units" {
  type        = number
  description = "Premium only: messaging units (1, 2, 4, 8 or 16)."
  default     = 1

  validation {
    condition     = contains([1, 2, 4, 8, 16], var.premium_messaging_units)
    error_message = "premium_messaging_units must be 1, 2, 4, 8 or 16."
  }
}

variable "local_auth_enabled" {
  type        = bool
  description = "Allow SAS (shared access key) authentication. Needed for the SAS rules below; set false (and create_sas_rules = false) to accept Entra ID tokens only."
  default     = true
}

variable "create_sas_rules" {
  type        = bool
  description = "Create a send-only and a listen-only SAS rule on every queue and topic (least privilege, no Manage)."
  default     = true

  validation {
    condition     = !var.create_sas_rules || var.local_auth_enabled
    error_message = "create_sas_rules needs local_auth_enabled = true."
  }
}

# ---------------------------------------------------------------------------
# Entities
# ---------------------------------------------------------------------------
variable "queues" {
  type = map(object({
    max_delivery_count                   = optional(number, 10)
    lock_duration                        = optional(string, "PT1M")
    default_message_ttl                  = optional(string, "P14D")
    dead_lettering_on_message_expiration = optional(bool, true)
    requires_session                     = optional(bool, false)
    requires_duplicate_detection         = optional(bool, false)
    max_size_in_megabytes                = optional(number, 1024)
  }))
  description = "Queues keyed by name. Messages that fail max_delivery_count times or expire (default_message_ttl, ISO 8601) go to the dead-letter queue. Session and duplicate-detection settings cannot be changed later."
  default = {
    orders = {}
  }

  validation {
    condition     = alltrue([for k in keys(var.queues) : can(regex("^[a-zA-Z0-9][a-zA-Z0-9._-]{0,258}[a-zA-Z0-9]$|^[a-zA-Z0-9]$", k))])
    error_message = "Queue names must be 1-260 letters, digits, periods, hyphens or underscores, starting and ending with a letter or digit."
  }

  validation {
    condition     = alltrue([for q in values(var.queues) : q.max_delivery_count >= 1])
    error_message = "max_delivery_count must be at least 1."
  }
}

variable "topics" {
  type = map(object({
    default_message_ttl          = optional(string, "P14D")
    requires_duplicate_detection = optional(bool, false)
    max_size_in_megabytes        = optional(number, 1024)
    support_ordering             = optional(bool, false)
    subscriptions = optional(map(object({
      max_delivery_count                   = optional(number, 10)
      lock_duration                        = optional(string, "PT1M")
      default_message_ttl                  = optional(string, "P14D")
      dead_lettering_on_message_expiration = optional(bool, true)
      requires_session                     = optional(bool, false)
    })), {})
  }))
  description = "Topics keyed by name, each with subscriptions keyed by name (every subscription gets its own copy of each message). Standard or Premium only."
  default = {
    order-events = {
      subscriptions = {
        billing  = {}
        shipping = {}
      }
    }
  }
}

# ---------------------------------------------------------------------------
# Entra ID access
# ---------------------------------------------------------------------------
variable "role_assignments" {
  type = map(object({
    principal_id = string
    role         = string
    queue        = optional(string)
    topic        = optional(string)
  }))
  description = "Entra ID data-plane roles keyed by label. Scope: the queue or topic named here, otherwise the namespace. Roles: Azure Service Bus Data Sender, Azure Service Bus Data Receiver, Azure Service Bus Data Owner."
  default     = {}

  validation {
    condition     = alltrue([for a in values(var.role_assignments) : contains(["Azure Service Bus Data Sender", "Azure Service Bus Data Receiver", "Azure Service Bus Data Owner"], a.role)])
    error_message = "role must be Azure Service Bus Data Sender, Azure Service Bus Data Receiver or Azure Service Bus Data Owner."
  }

  validation {
    condition     = alltrue([for a in values(var.role_assignments) : (a.queue == null || contains(keys(var.queues), coalesce(a.queue, "-"))) && (a.topic == null || contains(keys(var.topics), coalesce(a.topic, "-")))])
    error_message = "role_assignments queue / topic must name an entry of var.queues / var.topics."
  }
}
