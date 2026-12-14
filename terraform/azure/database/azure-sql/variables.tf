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
  description = "Azure region of the logical SQL server and database."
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
  default     = ["Microsoft.Sql"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-sql\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Server and authentication
# ---------------------------------------------------------------------------
variable "administrator_login" {
  type        = string
  description = "SQL authentication admin login. Its generated password goes to Key Vault (key_vault_id)."
  default     = "sqladmin"

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]{2,127}$", var.administrator_login)) && !contains(["admin", "administrator", "sa", "root", "dbmanager", "loginmanager", "dbo", "guest", "public"], lower(var.administrator_login))
    error_message = "administrator_login must be 3-128 letters, digits or underscores, start with a letter, and not be a reserved name (admin, sa, root, ...)."
  }
}

variable "entra_admin_object_id" {
  type        = string
  description = "Object ID of the Entra ID admin (best: a group of DBAs). Null = the identity running Terraform."
  default     = null
}

variable "entra_admin_login" {
  type        = string
  description = "Display name of the Entra ID admin (the group or user name). Null = \"terraform-deployer\"."
  default     = null
}

variable "entra_authentication_only" {
  type        = bool
  description = "Disable SQL authentication entirely (Entra ID only). Recommended for production once apps use managed identities."
  default     = false
}

variable "key_vault_id" {
  type        = string
  description = "Key Vault that stores the generated SQL admin password (security/key-vault: terraform output -raw key_vault_id). The caller needs Key Vault Secrets Officer on it. Null = the password only lives in Terraform state."
  default     = null
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
variable "public_network_access_enabled" {
  type        = bool
  description = "Keep the public endpoint (only firewall_rules / allowed_subnet_ids get in). False = private endpoint access only."
  default     = true
}

variable "firewall_rules" {
  type = map(object({
    start_ip_address = string
    end_ip_address   = string
  }))
  description = "Server firewall rules keyed by name, e.g. { office = { start_ip_address = \"203.0.113.10\", end_ip_address = \"203.0.113.10\" } }. Empty = nobody from the internet."
  default     = {}

  validation {
    condition     = alltrue([for r in values(var.firewall_rules) : can(cidrhost("${r.start_ip_address}/32", 0)) && can(cidrhost("${r.end_ip_address}/32", 0))])
    error_message = "firewall_rules start_ip_address and end_ip_address must be IPv4 addresses."
  }

  validation {
    condition     = alltrue([for r in values(var.firewall_rules) : !(r.start_ip_address == "0.0.0.0" && r.end_ip_address == "255.255.255.255")])
    error_message = "A firewall rule must not open the whole internet (0.0.0.0-255.255.255.255)."
  }
}

variable "allow_azure_services" {
  type        = bool
  description = "Add the 0.0.0.0 rule that lets every Azure service (in any tenant) through the firewall. Prefer allowed_subnet_ids or a private endpoint."
  default     = false
}

variable "allowed_subnet_ids" {
  type        = map(string)
  description = "Subnets (with the Microsoft.Sql service endpoint) allowed to connect, keyed by label (from foundation/vnet)."
  default     = {}
}

# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------
variable "database_name" {
  type        = string
  description = "Database name. Null = \"sqldb-<project>-<environment>\"."
  default     = null
}

variable "database_sku_name" {
  type        = string
  description = "Database SKU. Basic (5 DTU, 2 GB, ~$5/month) is the cheapest; GP_S_Gen5_1 is serverless General Purpose (1 vCore max, auto-pause, billed per second of use + storage); S0/S1, GP_Gen5_2 ... for steady load."
  default     = "Basic"

  validation {
    condition     = can(regex("^(Basic|S[0-9]+|P[0-9]+|GP_S_Gen5_[0-9]+|GP_Gen5_[0-9]+|BC_Gen5_[0-9]+|HS_Gen5_[0-9]+)$", var.database_sku_name))
    error_message = "database_sku_name must be a valid SKU such as Basic, S0, GP_S_Gen5_1 or GP_Gen5_2."
  }
}

variable "max_size_gb" {
  type        = number
  description = "Maximum database size in GB (Basic allows up to 2)."
  default     = 2

  validation {
    condition     = var.max_size_gb >= 1
    error_message = "max_size_gb must be at least 1."
  }
}

variable "serverless_auto_pause_delay_in_minutes" {
  type        = number
  description = "Serverless (GP_S_*) only: minutes of inactivity before the database pauses (-1 = never). The first connection after a pause takes ~1 minute."
  default     = 60

  validation {
    condition     = var.serverless_auto_pause_delay_in_minutes == -1 || (var.serverless_auto_pause_delay_in_minutes >= 15 && var.serverless_auto_pause_delay_in_minutes <= 10080)
    error_message = "serverless_auto_pause_delay_in_minutes must be -1 or between 15 and 10080."
  }
}

variable "serverless_min_capacity" {
  type        = number
  description = "Serverless (GP_S_*) only: minimum vCores while running."
  default     = 0.5
}

variable "zone_redundant" {
  type        = bool
  description = "Spread replicas across availability zones (General Purpose / Business Critical / Premium only; extra cost)."
  default     = false
}

variable "backup_storage_redundancy" {
  type        = string
  description = "Backup storage redundancy: Local (cheapest), Zone, Geo (geo-restore to another region) or GeoZone."
  default     = "Local"

  validation {
    condition     = contains(["Local", "Zone", "Geo", "GeoZone"], var.backup_storage_redundancy)
    error_message = "backup_storage_redundancy must be Local, Zone, Geo or GeoZone."
  }
}

variable "backup_retention_days" {
  type        = number
  description = "Point-in-time restore window in days (Basic: max 7)."
  default     = 7

  validation {
    condition     = var.backup_retention_days >= 1 && var.backup_retention_days <= 35
    error_message = "backup_retention_days must be between 1 and 35."
  }
}

variable "enable_delete_lock" {
  type        = bool
  description = "Put a CanNotDelete management lock on the database. Off for easy cleanup; turn on for production."
  default     = false
}

# ---------------------------------------------------------------------------
# Auditing
# ---------------------------------------------------------------------------
variable "auditing_storage_account_id" {
  type        = string
  description = "Storage account for server audit logs (storage/storage-account: terraform output -raw storage_account_id). The server's managed identity gets Storage Blob Data Contributor; no account key is used. Null = auditing off."
  default     = null

  validation {
    condition     = var.auditing_storage_account_id == null || can(regex("(?i)/providers/Microsoft.Storage/storageAccounts/[a-z0-9]{3,24}$", var.auditing_storage_account_id))
    error_message = "auditing_storage_account_id must be the resource ID of a storage account."
  }
}

variable "auditing_retention_in_days" {
  type        = number
  description = "Days audit logs are kept in the storage account (0 = forever)."
  default     = 90

  validation {
    condition     = var.auditing_retention_in_days >= 0 && var.auditing_retention_in_days <= 3285
    error_message = "auditing_retention_in_days must be between 0 and 3285."
  }
}
