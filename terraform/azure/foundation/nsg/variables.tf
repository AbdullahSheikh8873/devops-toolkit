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
  description = "Azure region of the NSGs (must match the VNet region)."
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
  description = "Existing resource group (create_resource_group = false), usually the VNet's group from foundation/resource-group. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-nsg\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Network security groups
# ---------------------------------------------------------------------------
variable "ssh_allowed_cidrs" {
  type        = list(string)
  description = "Source CIDRs allowed to reach port 22 in NSGs with allow_ssh_inbound = true (your office / VPN egress). Never 0.0.0.0/0. Prefer Azure Bastion."

  validation {
    condition     = length(var.ssh_allowed_cidrs) > 0 && alltrue([for c in var.ssh_allowed_cidrs : can(cidrnetmask(c)) && !endswith(c, "/0")])
    error_message = "ssh_allowed_cidrs must contain at least one IPv4 CIDR (e.g. 203.0.113.10/32) and no /0 range."
  }
}

variable "network_security_groups" {
  type = map(object({
    subnet_ids               = optional(map(string), {})
    allow_http_https_inbound = optional(bool, false)
    allow_ssh_inbound        = optional(bool, false)
    allow_vnet_inbound       = optional(bool, false)
    deny_all_inbound         = optional(bool, true)
    rules = optional(map(object({
      priority                   = number
      direction                  = optional(string, "Inbound")
      access                     = optional(string, "Allow")
      protocol                   = optional(string, "Tcp")
      source_address_prefixes    = list(string)
      source_port_range          = optional(string, "*")
      destination_address_prefix = optional(string, "*")
      destination_port_ranges    = list(string)
      description                = optional(string)
    })), {})
  }))
  description = "NSGs keyed by role (name: nsg-<project>-<environment>-<key>). subnet_ids: subnets to associate, keyed by any label (from foundation/vnet: terraform output -json subnet_ids). Built-in rules: allow_http_https_inbound (80/443 from Internet, priority 100), allow_ssh_inbound (22 from ssh_allowed_cidrs, 110), allow_vnet_inbound (all from VirtualNetwork, 120), deny_all_inbound (allow the Azure load balancer probe at 4095, deny everything else at 4096). rules: extra rules with priorities 200-4000; source and destination prefixes accept CIDRs or service tags."
  default = {
    web = {
      allow_http_https_inbound = true
    }
    app = {
      allow_ssh_inbound  = true
      allow_vnet_inbound = true
    }
  }

  validation {
    condition     = alltrue([for k in keys(var.network_security_groups) : can(regex("^[a-z0-9][a-z0-9-]{0,30}$", k))])
    error_message = "network_security_groups keys must be 1-31 lowercase letters, digits and hyphens."
  }

  validation {
    condition = alltrue(flatten([
      for nsg in values(var.network_security_groups) : [
        for r in values(nsg.rules) : r.priority >= 200 && r.priority <= 4000
      ]
    ]))
    error_message = "Custom rule priorities must be between 200 and 4000 (100-199 and 4095-4096 are used by the built-in rules)."
  }

  validation {
    condition = alltrue(flatten([
      for nsg in values(var.network_security_groups) : [
        for r in values(nsg.rules) : contains(["Inbound", "Outbound"], r.direction) && contains(["Allow", "Deny"], r.access) && contains(["Tcp", "Udp", "Icmp", "Esp", "Ah", "*"], r.protocol)
      ]
    ]))
    error_message = "Rule direction must be Inbound/Outbound, access Allow/Deny, protocol Tcp, Udp, Icmp, Esp, Ah or *."
  }

  validation {
    condition = alltrue(flatten([
      for nsg in values(var.network_security_groups) : [
        for r in values(nsg.rules) : !(r.direction == "Inbound" && r.access == "Allow" && length(setintersection(toset(r.source_address_prefixes), toset(["*", "0.0.0.0/0", "Internet", "Any"]))) > 0 && length(setsubtract(toset(r.destination_port_ranges), toset(["80", "443"]))) > 0)
      ]
    ]))
    error_message = "Inbound Allow rules from the internet (*, 0.0.0.0/0, Internet, Any) are only allowed on ports 80 and 443."
  }
}
