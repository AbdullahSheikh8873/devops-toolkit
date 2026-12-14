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
  description = "Azure region of the resource group. DNS zones themselves are global."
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
  default     = ["Microsoft.Network"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-dns\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Public zone and records
# ---------------------------------------------------------------------------
variable "zone_name" {
  type        = string
  description = "Public DNS zone, e.g. acme.com or dev.acme.com. Delegate it at your registrar (or parent zone) to the name_servers output."

  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$", var.zone_name))
    error_message = "zone_name must be a lowercase domain name such as acme.com."
  }
}

variable "a_records" {
  type = map(object({
    records            = optional(list(string), [])
    target_resource_id = optional(string)
    ttl                = optional(number, 300)
  }))
  description = "A record sets keyed by relative name (\"@\" = zone apex, \"www\", ...). records: IPv4 addresses, e.g. the public IP of networking/application-gateway. target_resource_id: alias to an Azure public IP / Front Door instead of fixed IPs."
  default     = {}

  validation {
    condition     = alltrue([for r in values(var.a_records) : (length(r.records) > 0) != (r.target_resource_id != null)])
    error_message = "Every A record needs either records or target_resource_id, not both."
  }

  validation {
    condition     = alltrue(flatten([for r in values(var.a_records) : [for ip in r.records : can(cidrhost("${ip}/32", 0))]]))
    error_message = "a_records records must be IPv4 addresses."
  }
}

variable "cname_records" {
  type = map(object({
    record = string
    ttl    = optional(number, 300)
  }))
  description = "CNAME record sets keyed by relative name (not \"@\": the apex cannot be a CNAME), e.g. { www = { record = \"fde-acme-dev-abc123.z01.azurefd.net\" } }."
  default     = {}

  validation {
    condition     = !contains(keys(var.cname_records), "@")
    error_message = "The zone apex (@) cannot hold a CNAME; use an A record alias (target_resource_id) instead."
  }
}

variable "txt_records" {
  type = map(object({
    values = list(string)
    ttl    = optional(number, 3600)
  }))
  description = "TXT record sets keyed by relative name, e.g. { \"@\" = { values = [\"v=spf1 -all\"] } } or domain verification tokens."
  default     = {}
}

# ---------------------------------------------------------------------------
# Private zone
# ---------------------------------------------------------------------------
variable "private_zone_name" {
  type        = string
  description = "Optional private DNS zone, e.g. internal.acme.com or a Private Link zone such as privatelink.blob.core.windows.net. Null = none."
  default     = null
}

variable "private_zone_vnet_links" {
  type = map(object({
    virtual_network_id   = string
    registration_enabled = optional(bool, false)
  }))
  description = "VNets that resolve the private zone, keyed by label (from foundation/vnet: terraform output -raw vnet_id). registration_enabled = true auto-registers VM host names (one registration zone per VNet)."
  default     = {}
}

variable "private_a_records" {
  type = map(object({
    records = list(string)
    ttl     = optional(number, 300)
  }))
  description = "A records in the private zone keyed by relative name, e.g. { db = { records = [\"10.20.2.10\"] } }."
  default     = {}
}

variable "private_cname_records" {
  type = map(object({
    record = string
    ttl    = optional(number, 300)
  }))
  description = "CNAME records in the private zone keyed by relative name."
  default     = {}
}
