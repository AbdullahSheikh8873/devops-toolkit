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
  description = "Azure region of the storage account."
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
  default     = ["Microsoft.Storage", "Microsoft.Network"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-storage\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Storage account
# ---------------------------------------------------------------------------
variable "storage_account_name" {
  type        = string
  description = "Exact storage account name (globally unique). Null = \"st<project><environment><random>\", shortened to 24 chars."
  default     = null

  validation {
    condition     = var.storage_account_name == null || can(regex("^[a-z0-9]{3,24}$", var.storage_account_name))
    error_message = "storage_account_name must be 3-24 lowercase letters and digits."
  }
}

variable "account_replication_type" {
  type        = string
  description = "Redundancy. LRS is the cheapest; ZRS survives a zone outage, GZRS/RAGZRS a region outage."
  default     = "LRS"

  validation {
    condition     = contains(["LRS", "ZRS", "GRS", "RAGRS", "GZRS", "RAGZRS"], var.account_replication_type)
    error_message = "account_replication_type must be one of: LRS, ZRS, GRS, RAGRS, GZRS, RAGZRS."
  }
}

variable "access_tier" {
  type        = string
  description = "Default access tier of new blobs: Hot (frequent access) or Cool (cheaper storage, higher access cost)."
  default     = "Hot"

  validation {
    condition     = contains(["Hot", "Cool"], var.access_tier)
    error_message = "access_tier must be Hot or Cool."
  }
}

variable "shared_access_key_enabled" {
  type        = bool
  description = "Allow account-key and account-SAS authentication. False = Entra ID (RBAC) only, the secure default; some tools (AzCopy with keys, SMB) need true."
  default     = false
}

variable "containers" {
  type        = list(string)
  description = "Private blob containers to create (azurerm_storage_container with storage_account_id, as azurerm 5.x requires)."
  default     = ["data"]

  validation {
    condition     = alltrue([for c in var.containers : can(regex("^[a-z0-9](?:[a-z0-9]|-[a-z0-9]){2,62}$", c))])
    error_message = "Container names must be 3-63 chars: lowercase letters, digits and single hyphens, starting and ending with a letter or digit."
  }
}

variable "change_feed_enabled" {
  type        = bool
  description = "Blob change feed (ordered log of changes; needed for point-in-time restore and some event pipelines). Billed per change."
  default     = false
}

variable "sas_expiration_period" {
  type        = string
  description = "Maximum recommended SAS lifetime (DD.HH:MM:SS); longer SAS tokens are logged."
  default     = "01.00:00:00"

  validation {
    condition     = can(regex("^\\d+\\.\\d{2}:\\d{2}:\\d{2}$", var.sas_expiration_period))
    error_message = "sas_expiration_period must look like DD.HH:MM:SS, e.g. 01.00:00:00."
  }
}

# ---------------------------------------------------------------------------
# Data protection and lifecycle
# ---------------------------------------------------------------------------
variable "blob_soft_delete_retention_days" {
  type        = number
  description = "Days a deleted blob can be restored."
  default     = 7

  validation {
    condition     = var.blob_soft_delete_retention_days >= 1 && var.blob_soft_delete_retention_days <= 365
    error_message = "blob_soft_delete_retention_days must be between 1 and 365."
  }
}

variable "container_soft_delete_retention_days" {
  type        = number
  description = "Days a deleted container can be restored."
  default     = 7

  validation {
    condition     = var.container_soft_delete_retention_days >= 1 && var.container_soft_delete_retention_days <= 365
    error_message = "container_soft_delete_retention_days must be between 1 and 365."
  }
}

variable "noncurrent_version_expiration_days" {
  type        = number
  description = "Days after which old blob versions and snapshots are deleted by the lifecycle policy."
  default     = 90

  validation {
    condition     = var.noncurrent_version_expiration_days >= 1
    error_message = "noncurrent_version_expiration_days must be at least 1."
  }
}

variable "lifecycle_prefix_match" {
  type        = list(string)
  description = "Container/prefix filters for the tiering rule, e.g. [\"data/logs/\"]. Empty = every block blob."
  default     = []
}

variable "lifecycle_tier_to_cool_after_days" {
  type        = number
  description = "Move current blobs to Cool after this many days without access. Null = never."
  default     = 30
}

variable "lifecycle_tier_to_cold_after_days" {
  type        = number
  description = "Move current blobs to Cold after this many days without access. Null = never."
  default     = null
}

variable "lifecycle_delete_after_days" {
  type        = number
  description = "Delete current blobs this many days after their last modification. Null = keep forever."
  default     = null
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
variable "public_network_access_enabled" {
  type        = bool
  description = "Keep the public endpoint (still default-deny: only allowed_ip_ranges / allowed_subnet_ids get in). Set false together with enable_private_endpoint for private-only access."
  default     = true
}

variable "allowed_ip_ranges" {
  type        = list(string)
  description = "Public IPs / CIDRs allowed to reach the data plane (your office or CI egress). Empty = no public IP access at all (management via Terraform still works)."
  default     = []

  validation {
    condition     = alltrue([for ip in var.allowed_ip_ranges : can(cidrhost(strcontains(ip, "/") ? ip : "${ip}/32", 0))])
    error_message = "allowed_ip_ranges must contain IPv4 addresses or CIDR ranges."
  }
}

variable "allowed_subnet_ids" {
  type        = list(string)
  description = "Subnets with the Microsoft.Storage service endpoint allowed to reach the account (foundation/vnet: terraform output -json subnet_ids | jq -r .data)."
  default     = []
}

variable "enable_private_endpoint" {
  type        = bool
  description = "Create a private endpoint for the blob service (~$7.30/month + data)."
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
  description = "privatelink.blob.core.windows.net zone ID(s) for the endpoint's DNS record (networking/dns-zone with private_zone_name = \"privatelink.blob.core.windows.net\"). Empty = manage DNS yourself."
  default     = []
}

# ---------------------------------------------------------------------------
# Access, protection and logging
# ---------------------------------------------------------------------------
variable "blob_data_contributor_principal_ids" {
  type        = list(string)
  description = "Object IDs of users, groups or managed identities that get Storage Blob Data Contributor on the account (e.g. an app's identity)."
  default     = []
}

variable "grant_current_principal_access" {
  type        = bool
  description = "Give the identity running Terraform Storage Blob Data Contributor, so it can upload with az storage --auth-mode login right away."
  default     = true
}

variable "enable_delete_lock" {
  type        = bool
  description = "Put a CanNotDelete management lock on the account. Off for easy cleanup; turn on for production."
  default     = false
}

variable "log_analytics_workspace_id" {
  type        = string
  description = "Send blob read/write/delete logs and transaction metrics to this workspace (monitoring/log-analytics-monitor: terraform output -raw log_analytics_workspace_id). Null = off (logs are billed per GB)."
  default     = null
}
