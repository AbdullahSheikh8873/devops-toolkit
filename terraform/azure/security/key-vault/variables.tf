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
  description = "Azure region of the key vault."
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
  default     = ["Microsoft.KeyVault", "Microsoft.Network"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-kv\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Key Vault
# ---------------------------------------------------------------------------
variable "key_vault_name" {
  type        = string
  description = "Exact vault name (globally unique, 3-24 chars). Null = \"kv-<project>-<environment>-<random>\"."
  default     = null

  validation {
    condition     = var.key_vault_name == null || can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,22}[a-zA-Z0-9]$", var.key_vault_name))
    error_message = "key_vault_name must be 3-24 letters, digits and hyphens, start with a letter and not end with a hyphen."
  }
}

variable "sku_name" {
  type        = string
  description = "standard (software-protected keys) or premium (adds HSM-protected keys)."
  default     = "standard"

  validation {
    condition     = contains(["standard", "premium"], var.sku_name)
    error_message = "sku_name must be standard or premium."
  }
}

variable "purge_protection_enabled" {
  type        = bool
  description = "Purge protection: deleted vaults and secrets cannot be purged before soft_delete_retention_days. Cannot be turned off again. Off for practice (lets you destroy and recreate); turn on for production."
  default     = false
}

variable "soft_delete_retention_days" {
  type        = number
  description = "Days a deleted vault / secret stays recoverable (soft delete is always on). Fixed at creation."
  default     = 7

  validation {
    condition     = var.soft_delete_retention_days >= 7 && var.soft_delete_retention_days <= 90
    error_message = "soft_delete_retention_days must be between 7 and 90."
  }
}

variable "enabled_for_disk_encryption" {
  type        = bool
  description = "Allow Azure Disk Encryption to retrieve secrets and unwrap keys."
  default     = false
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
variable "public_network_access_enabled" {
  type        = bool
  description = "Keep the public endpoint. Set false together with enable_private_endpoint for private-only access (Terraform must then run inside the VNet)."
  default     = true
}

variable "allowed_ip_ranges" {
  type        = list(string)
  description = "Public IPs / CIDRs allowed through the vault firewall (your office or CI egress). Setting this or allowed_subnet_ids switches the default action to Deny."
  default     = []

  validation {
    condition     = alltrue([for ip in var.allowed_ip_ranges : can(cidrhost(strcontains(ip, "/") ? ip : "${ip}/32", 0))])
    error_message = "allowed_ip_ranges must contain IPv4 addresses or CIDR ranges."
  }
}

variable "allowed_subnet_ids" {
  type        = list(string)
  description = "Subnets with the Microsoft.KeyVault service endpoint allowed through the firewall (foundation/vnet: terraform output -json subnet_ids | jq -r .data)."
  default     = []
}

variable "enable_private_endpoint" {
  type        = bool
  description = "Create a private endpoint for the vault (~$7.30/month + data)."
  default     = false
}

variable "private_endpoint_subnet_id" {
  type        = string
  description = "Subnet of the private endpoint (from foundation/vnet). Required when enable_private_endpoint = true."
  default     = null

  validation {
    condition     = !var.enable_private_endpoint || var.private_endpoint_subnet_id != null
    error_message = "private_endpoint_subnet_id is required when enable_private_endpoint = true."
  }
}

variable "private_dns_zone_ids" {
  type        = list(string)
  description = "privatelink.vaultcore.azure.net zone ID(s) for the endpoint's DNS record (networking/dns-zone with private_zone_name = \"privatelink.vaultcore.azure.net\"). Empty = manage DNS yourself."
  default     = []
}

# ---------------------------------------------------------------------------
# Access, example secret and logging
# ---------------------------------------------------------------------------
variable "role_assignments" {
  type = map(object({
    principal_id = string
    role         = string
  }))
  description = "Vault-scoped Azure RBAC assignments keyed by label, e.g. { app = { principal_id = \"<identity principal ID>\", role = \"Key Vault Secrets User\" } }. Roles: Key Vault Secrets User (read secrets), Key Vault Secrets Officer (manage secrets), Key Vault Crypto User, Key Vault Certificates Officer, Key Vault Reader, Key Vault Administrator."
  default     = {}

  validation {
    condition = alltrue([for a in values(var.role_assignments) : contains([
      "Key Vault Administrator", "Key Vault Reader", "Key Vault Secrets User", "Key Vault Secrets Officer",
      "Key Vault Crypto User", "Key Vault Crypto Officer", "Key Vault Crypto Service Encryption User",
      "Key Vault Certificates Officer", "Key Vault Certificate User",
    ], a.role)])
    error_message = "role_assignments role must be a built-in Key Vault data-plane role, e.g. Key Vault Secrets User."
  }
}

variable "grant_current_principal_access" {
  type        = bool
  description = "Give the identity running Terraform Key Vault Administrator, so it can create the example secret and other folders can write secrets (azure-sql, postgresql-flexible)."
  default     = true
}

variable "create_example_secret" {
  type        = bool
  description = "Create example-secret with a generated value, to show the pattern."
  default     = true
}

variable "log_analytics_workspace_id" {
  type        = string
  description = "Send audit logs (every secret/key access) and metrics to this workspace (monitoring/log-analytics-monitor: terraform output -raw log_analytics_workspace_id). Null = off."
  default     = null
}
