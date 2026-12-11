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
  description = "Azure region of the virtual network."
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-network\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Virtual network and subnets
# ---------------------------------------------------------------------------
variable "address_space" {
  type        = list(string)
  description = "Address space of the VNet. Must not overlap peered networks, on-premises ranges or the AKS service CIDR."
  default     = ["10.20.0.0/16"]

  validation {
    condition     = length(var.address_space) > 0 && alltrue([for c in var.address_space : can(cidrnetmask(c))])
    error_message = "address_space must contain at least one IPv4 CIDR, e.g. 10.20.0.0/16."
  }
}

variable "dns_servers" {
  type        = list(string)
  description = "Custom DNS servers for the VNet. Empty = Azure-provided DNS."
  default     = []
}

variable "subnets" {
  type = map(object({
    address_prefixes                  = list(string)
    name                              = optional(string)
    service_endpoints                 = optional(list(string), [])
    private_endpoint_network_policies = optional(string, "Enabled")
    default_outbound_access_enabled   = optional(bool, false)
    nat_gateway                       = optional(bool, false)
    delegation = optional(object({
      name         = string
      service_name = string
      actions      = optional(list(string))
    }))
  }))
  description = "Subnets keyed by role. name defaults to \"snet-<key>\", except reserved names (AzureBastionSubnet, GatewaySubnet, AzureFirewallSubnet, AppGatewaySubnet, ...) which are used as-is. service_endpoints become service_endpoint blocks (azurerm 5.x). nat_gateway = true attaches the NAT Gateway (when enable_nat_gateway = true). default_outbound_access_enabled = false makes the subnet private: VMs without a public IP, load balancer outbound rule or NAT Gateway have no internet access."
  default = {
    app = {
      address_prefixes = ["10.20.1.0/24"]
      nat_gateway      = true
    }
    data = {
      address_prefixes  = ["10.20.2.0/24"]
      service_endpoints = ["Microsoft.Storage", "Microsoft.KeyVault"]
    }
    aks = {
      address_prefixes = ["10.20.16.0/20"]
      nat_gateway      = true
    }
    AppGatewaySubnet = {
      address_prefixes = ["10.20.3.0/24"]
    }
    AzureBastionSubnet = {
      address_prefixes = ["10.20.255.0/26"]
    }
  }

  validation {
    condition = alltrue(flatten([
      for s in values(var.subnets) : [for p in s.address_prefixes : can(cidrnetmask(p))]
    ]))
    error_message = "Every subnet address prefix must be an IPv4 CIDR, e.g. 10.20.1.0/24."
  }

  validation {
    condition     = alltrue([for s in values(var.subnets) : contains(["Enabled", "Disabled", "NetworkSecurityGroupEnabled", "RouteTableEnabled"], s.private_endpoint_network_policies)])
    error_message = "private_endpoint_network_policies must be Enabled, Disabled, NetworkSecurityGroupEnabled or RouteTableEnabled."
  }

  validation {
    condition     = !contains(keys(var.subnets), "AzureBastionSubnet") || try(tonumber(split("/", var.subnets["AzureBastionSubnet"].address_prefixes[0])[1]) <= 26, false)
    error_message = "AzureBastionSubnet must be /26 or larger."
  }
}

# ---------------------------------------------------------------------------
# NAT Gateway (explicit outbound internet for private subnets)
# ---------------------------------------------------------------------------
variable "enable_nat_gateway" {
  type        = bool
  description = "Create a NAT Gateway with a static public IP and attach it to every subnet with nat_gateway = true (~$33/month + data)."
  default     = false
}

variable "nat_gateway_idle_timeout_in_minutes" {
  type        = number
  description = "TCP idle timeout of the NAT Gateway in minutes."
  default     = 4

  validation {
    condition     = var.nat_gateway_idle_timeout_in_minutes >= 4 && var.nat_gateway_idle_timeout_in_minutes <= 120
    error_message = "nat_gateway_idle_timeout_in_minutes must be between 4 and 120."
  }
}

variable "nat_gateway_zones" {
  type        = list(string)
  description = "Availability zone for the NAT Gateway and its public IP (one zone at most for a Standard NAT Gateway). Empty = no zone (regional)."
  default     = []

  validation {
    condition     = length(var.nat_gateway_zones) <= 1
    error_message = "A Standard NAT Gateway lives in at most one availability zone."
  }
}
