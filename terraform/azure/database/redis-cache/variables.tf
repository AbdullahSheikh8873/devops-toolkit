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
  description = "Azure region of the cache."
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
  default     = ["Microsoft.Cache"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-redis\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Cache type
# ---------------------------------------------------------------------------
variable "cache_type" {
  type        = string
  description = "redis_cache: Azure Cache for Redis (azurerm_redis_cache, Basic C0 default). managed_redis: Azure Managed Redis (azurerm_managed_redis), Microsoft's successor service; use it for new production workloads."
  default     = "redis_cache"

  validation {
    condition     = contains(["redis_cache", "managed_redis"], var.cache_type)
    error_message = "cache_type must be redis_cache or managed_redis."
  }
}

variable "access_keys_authentication_enabled" {
  type        = bool
  description = "Allow access-key authentication besides Entra ID. True keeps redis-cli with a key working; set false for Entra ID only (clients need token support)."
  default     = true
}

variable "data_owner_principal_ids" {
  type        = list(string)
  description = "Object IDs (users, groups, managed identities) that get Entra ID data access (Data Owner access policy), e.g. an app's managed identity."
  default     = []
}

variable "grant_current_principal_access" {
  type        = bool
  description = "Give the identity running Terraform Entra ID data access, so you can connect with a token right away."
  default     = true
}

# ---------------------------------------------------------------------------
# Azure Cache for Redis (cache_type = "redis_cache")
# ---------------------------------------------------------------------------
variable "sku_name" {
  type        = string
  description = "Tier: Basic (single node, no SLA, the cheapest), Standard (replicated, SLA) or Premium (clustering, persistence, zones, VNet)."
  default     = "Basic"

  validation {
    condition     = contains(["Basic", "Standard", "Premium"], var.sku_name)
    error_message = "sku_name must be Basic, Standard or Premium."
  }
}

variable "capacity" {
  type        = number
  description = "Size within the tier: C0 (250 MB) to C6 (53 GB) for Basic/Standard, P1-P5 for Premium."
  default     = 0

  validation {
    condition     = var.capacity >= 0 && var.capacity <= 6
    error_message = "capacity must be between 0 and 6 (Premium: 1-5)."
  }

  validation {
    condition     = var.sku_name != "Premium" || (var.capacity >= 1 && var.capacity <= 5)
    error_message = "Premium capacity must be between 1 and 5."
  }
}

variable "zones" {
  type        = list(string)
  description = "Premium only: availability zones of the cache nodes. Empty = no zone."
  default     = []
}

variable "maxmemory_policy" {
  type        = string
  description = "Eviction policy when memory is full: volatile-lru (evict keys with a TTL, the Azure default), allkeys-lru (pure cache), noeviction, ..."
  default     = "volatile-lru"

  validation {
    condition     = contains(["volatile-lru", "allkeys-lru", "volatile-lfu", "allkeys-lfu", "volatile-random", "allkeys-random", "volatile-ttl", "noeviction"], var.maxmemory_policy)
    error_message = "maxmemory_policy must be a valid Redis eviction policy."
  }
}

# ---------------------------------------------------------------------------
# Azure Managed Redis (cache_type = "managed_redis")
# ---------------------------------------------------------------------------
variable "managed_redis_sku_name" {
  type        = string
  description = "Azure Managed Redis SKU, e.g. Balanced_B0 (smallest), Balanced_B1, MemoryOptimized_M10, ComputeOptimized_X3."
  default     = "Balanced_B0"

  validation {
    condition     = can(regex("^(Balanced_B|MemoryOptimized_M|ComputeOptimized_X|FlashOptimized_A)[0-9]+$", var.managed_redis_sku_name))
    error_message = "managed_redis_sku_name must look like Balanced_B0, MemoryOptimized_M10 or ComputeOptimized_X3."
  }
}

variable "managed_redis_high_availability_enabled" {
  type        = bool
  description = "Replicate Azure Managed Redis across nodes for the SLA (doubles the cost). Off for dev."
  default     = false
}
