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
  description = "Azure region of Azure Bastion (same region as its VNet)."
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-bastion\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Bastion
# ---------------------------------------------------------------------------
variable "sku" {
  type        = string
  description = "Bastion SKU. Developer: free, 1 session, portal only, limited regions. Basic (~$140/month): dedicated, portal SSH/RDP. Standard (~$212/month + scale units): native client (az network bastion ssh), file copy, IP connect, scaling. Premium adds session recording."
  default     = "Basic"

  validation {
    condition     = contains(["Developer", "Basic", "Standard", "Premium"], var.sku)
    error_message = "sku must be Developer, Basic, Standard or Premium."
  }
}

variable "subnet_id" {
  type        = string
  description = "AzureBastionSubnet (/26 or larger) of the VNet (from foundation/vnet: terraform output -json subnet_ids | jq -r .AzureBastionSubnet). Required for Basic, Standard and Premium; ignored for Developer."
  default     = null

  validation {
    condition     = var.subnet_id == null || can(regex("/subnets/AzureBastionSubnet$", coalesce(var.subnet_id, "-")))
    error_message = "subnet_id must point to a subnet named AzureBastionSubnet."
  }

  validation {
    condition     = var.sku == "Developer" || var.subnet_id != null
    error_message = "subnet_id is required for the Basic, Standard and Premium SKUs."
  }
}

variable "virtual_network_id" {
  type        = string
  description = "VNet to reach with the Developer SKU (from foundation/vnet: terraform output -raw vnet_id). Ignored for other SKUs."
  default     = null

  validation {
    condition     = var.sku != "Developer" || var.virtual_network_id != null
    error_message = "virtual_network_id is required for the Developer SKU."
  }
}

variable "zones" {
  type        = list(string)
  description = "Availability zones of Bastion and its public IP (Basic and higher, in regions with zones). Empty = no zone."
  default     = []

  validation {
    condition     = alltrue([for z in var.zones : contains(["1", "2", "3"], z)])
    error_message = "zones may only contain \"1\", \"2\" and \"3\"."
  }
}

variable "copy_paste_enabled" {
  type        = bool
  description = "Allow clipboard copy/paste in browser sessions. Disable where data exfiltration is a concern."
  default     = true
}

variable "scale_units" {
  type        = number
  description = "Standard/Premium only: instances (2 = ~40 concurrent RDP / 80 SSH sessions). Each unit above 2 adds cost."
  default     = 2

  validation {
    condition     = var.scale_units >= 2 && var.scale_units <= 50
    error_message = "scale_units must be between 2 and 50."
  }
}

variable "tunneling_enabled" {
  type        = bool
  description = "Standard/Premium only: native client support (az network bastion ssh / rdp / tunnel)."
  default     = true
}

variable "file_copy_enabled" {
  type        = bool
  description = "Standard/Premium only: file upload/download through native RDP clients."
  default     = false
}

variable "ip_connect_enabled" {
  type        = bool
  description = "Standard/Premium only: connect to any private IP (peered or on-premises), not just Azure VMs."
  default     = false
}
