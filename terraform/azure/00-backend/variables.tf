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
  description = "Azure region for the state resource group and storage account."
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
  default     = ["Microsoft.Storage"]
}

# ---------------------------------------------------------------------------
# State storage
# ---------------------------------------------------------------------------
variable "resource_group_name" {
  type        = string
  description = "Name of the resource group created for the state account. Null = \"rg-<project>-tfstate\"."
  default     = null

  validation {
    condition     = var.resource_group_name == null || can(regex("^[-\\w.()]{1,89}[-\\w()]$", var.resource_group_name))
    error_message = "resource_group_name must be 1-90 chars: letters, digits, underscores, hyphens, periods and parentheses, not ending in a period."
  }
}

variable "storage_account_name" {
  type        = string
  description = "Exact storage account name (globally unique). Null = \"st<project>tfstate<random>\", shortened to 24 chars."
  default     = null

  validation {
    condition     = var.storage_account_name == null || can(regex("^[a-z0-9]{3,24}$", var.storage_account_name))
    error_message = "storage_account_name must be 3-24 lowercase letters and digits."
  }
}

variable "container_name" {
  type        = string
  description = "Blob container that holds the state files."
  default     = "tfstate"

  validation {
    condition     = can(regex("^[a-z0-9](?:[a-z0-9]|-[a-z0-9]){2,62}$", var.container_name))
    error_message = "container_name must be 3-63 chars: lowercase letters, digits and single hyphens, starting and ending with a letter or digit."
  }
}

variable "account_replication_type" {
  type        = string
  description = "Storage redundancy. LRS is the cheapest; use ZRS or GZRS for production state."
  default     = "LRS"

  validation {
    condition     = contains(["LRS", "ZRS", "GRS", "RAGRS", "GZRS", "RAGZRS"], var.account_replication_type)
    error_message = "account_replication_type must be one of: LRS, ZRS, GRS, RAGRS, GZRS, RAGZRS."
  }
}

variable "blob_soft_delete_retention_days" {
  type        = number
  description = "Days a deleted state blob (or overwritten version) can be restored."
  default     = 30

  validation {
    condition     = var.blob_soft_delete_retention_days >= 1 && var.blob_soft_delete_retention_days <= 365
    error_message = "blob_soft_delete_retention_days must be between 1 and 365."
  }
}

variable "container_soft_delete_retention_days" {
  type        = number
  description = "Days a deleted container can be restored."
  default     = 30

  validation {
    condition     = var.container_soft_delete_retention_days >= 1 && var.container_soft_delete_retention_days <= 365
    error_message = "container_soft_delete_retention_days must be between 1 and 365."
  }
}

variable "noncurrent_version_expiration_days" {
  type        = number
  description = "Days after which old (noncurrent) state blob versions are deleted by a lifecycle rule."
  default     = 90

  validation {
    condition     = var.noncurrent_version_expiration_days >= 1
    error_message = "noncurrent_version_expiration_days must be at least 1."
  }
}

variable "allowed_ip_ranges" {
  type        = list(string)
  description = "Public IPs / CIDRs allowed to reach the state account (your office or CI egress IPs). Empty = reachable from any network, still Entra ID authentication only."
  default     = []

  validation {
    condition     = alltrue([for ip in var.allowed_ip_ranges : can(cidrhost(strcontains(ip, "/") ? ip : "${ip}/32", 0))])
    error_message = "allowed_ip_ranges must contain IPv4 addresses or CIDR ranges."
  }
}

variable "state_contributor_principal_ids" {
  type        = list(string)
  description = "Object IDs of extra users, groups, service principals or managed identities (e.g. CI) that get Storage Blob Data Contributor on the state account."
  default     = []
}

variable "grant_current_principal_access" {
  type        = bool
  description = "Give the identity running Terraform Storage Blob Data Contributor on the state account, so it can use the backend right away."
  default     = true
}

variable "enable_delete_lock" {
  type        = bool
  description = "Put a CanNotDelete management lock on the state account. Off for easy cleanup; turn on for production."
  default     = false
}
