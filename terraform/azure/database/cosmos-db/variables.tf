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
  description = "Azure region of the Cosmos DB account (first geo location)."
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
  default     = ["Microsoft.DocumentDB"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-cosmos\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Account
# ---------------------------------------------------------------------------
variable "capacity_mode" {
  type        = string
  description = "serverless: pay per request unit consumed, no minimum (best for dev and spiky traffic, single region). provisioned: autoscale throughput on the database (steady traffic, multi-region)."
  default     = "serverless"

  validation {
    condition     = contains(["serverless", "provisioned"], var.capacity_mode)
    error_message = "capacity_mode must be serverless or provisioned."
  }
}

variable "free_tier_enabled" {
  type        = bool
  description = "Provisioned mode only: Cosmos DB free tier (first 1000 RU/s and 25 GB free). One free-tier account per subscription; cannot be changed after creation."
  default     = false
}

variable "consistency_level" {
  type        = string
  description = "Default consistency: Session (read-your-writes per client, the usual choice), Eventual, ConsistentPrefix, BoundedStaleness or Strong."
  default     = "Session"

  validation {
    condition     = contains(["Eventual", "ConsistentPrefix", "Session", "BoundedStaleness", "Strong"], var.consistency_level)
    error_message = "consistency_level must be Eventual, ConsistentPrefix, Session, BoundedStaleness or Strong."
  }
}

variable "local_authentication_enabled" {
  type        = bool
  description = "Allow account keys / connection strings. False = Entra ID (data-plane RBAC) only, the secure default; apps use managed identities with the Data Contributor role."
  default     = false
}

variable "zone_redundant" {
  type        = bool
  description = "Spread the region's replicas across availability zones (extra cost on provisioned throughput; fixed at creation)."
  default     = false
}

variable "allowed_ip_ranges" {
  type        = list(string)
  description = "IPs / CIDRs allowed to reach the account (portal access needs the Azure portal IPs too). Empty = all networks (still Entra ID authentication only when local auth is off)."
  default     = []

  validation {
    condition     = alltrue([for ip in var.allowed_ip_ranges : can(cidrhost(strcontains(ip, "/") ? ip : "${ip}/32", 0))])
    error_message = "allowed_ip_ranges must contain IPv4 addresses or CIDR ranges."
  }
}

variable "backup_type" {
  type        = string
  description = "Backup policy: Continuous7Days (point-in-time restore for 7 days, no backup storage charge), Continuous30Days (paid), or Periodic (every 4 h, 8 h retention)."
  default     = "Continuous7Days"

  validation {
    condition     = contains(["Continuous7Days", "Continuous30Days", "Periodic"], var.backup_type)
    error_message = "backup_type must be Continuous7Days, Continuous30Days or Periodic."
  }
}

# ---------------------------------------------------------------------------
# Database and containers
# ---------------------------------------------------------------------------
variable "database_name" {
  type        = string
  description = "SQL (NoSQL API) database name."
  default     = "appdb"

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9_-]{0,254}$", var.database_name))
    error_message = "database_name must be 1-255 letters, digits, hyphens or underscores."
  }
}

variable "autoscale_max_throughput" {
  type        = number
  description = "Provisioned mode: maximum autoscale RU/s shared by the database's containers (scales between 10% and 100%). 1000 = 100-1000 RU/s."
  default     = 1000

  validation {
    condition     = var.autoscale_max_throughput >= 1000 && var.autoscale_max_throughput % 1000 == 0
    error_message = "autoscale_max_throughput must be a multiple of 1000, at least 1000."
  }
}

variable "containers" {
  type = map(object({
    partition_key_paths = list(string)
    default_ttl         = optional(number)
    unique_key_paths    = optional(list(list(string)), [])
  }))
  description = "Containers keyed by name. partition_key_paths: one path (e.g. [\"/tenantId\"]) or up to 3 for hierarchical keys. default_ttl: seconds (-1 = per-item TTL, null = no expiry). Partition keys cannot be changed later."
  default = {
    items = {
      partition_key_paths = ["/pk"]
    }
  }

  validation {
    condition     = alltrue([for c in values(var.containers) : length(c.partition_key_paths) >= 1 && length(c.partition_key_paths) <= 3 && alltrue([for p in c.partition_key_paths : startswith(p, "/")])])
    error_message = "Each container needs 1-3 partition key paths starting with /."
  }
}

# ---------------------------------------------------------------------------
# Access and protection
# ---------------------------------------------------------------------------
variable "data_contributor_principal_ids" {
  type        = list(string)
  description = "Principal (object) IDs that get the Cosmos DB Built-in Data Contributor role (read/write items), e.g. an app's managed identity."
  default     = []
}

variable "grant_current_principal_access" {
  type        = bool
  description = "Give the identity running Terraform the Data Contributor role, so you can use Data Explorer / SDKs with Entra ID right away."
  default     = true
}

variable "enable_delete_lock" {
  type        = bool
  description = "Put a CanNotDelete management lock on the account. Off for easy cleanup; turn on for production."
  default     = false
}
