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
  description = "Azure region of the PostgreSQL Flexible Server."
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
  default     = ["Microsoft.DBforPostgreSQL", "Microsoft.Network"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-psql\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Server
# ---------------------------------------------------------------------------
variable "postgresql_version" {
  type        = string
  description = "PostgreSQL major version. Major upgrades are in-place but one-way: test them on a copy first."
  default     = "17"

  validation {
    condition     = contains(["13", "14", "15", "16", "17", "18"], var.postgresql_version)
    error_message = "postgresql_version must be one of 13-18."
  }
}

variable "sku_name" {
  type        = string
  description = "Compute SKU: B_Standard_B1ms (Burstable, 1 vCore / 2 GiB, the cheapest), GP_Standard_D2ds_v5 (General Purpose), MO_Standard_E2ds_v5 (Memory Optimized)."
  default     = "B_Standard_B1ms"

  validation {
    condition     = can(regex("^(B|GP|MO)_Standard_[A-Za-z0-9_]+$", var.sku_name))
    error_message = "sku_name must look like B_Standard_B1ms, GP_Standard_D2ds_v5 or MO_Standard_E2ds_v5."
  }
}

variable "storage_mb" {
  type        = number
  description = "Storage size in MiB (32768 = 32 GiB, the minimum). Auto-grow is on; storage can grow but never shrink."
  default     = 32768

  validation {
    condition     = contains([32768, 65536, 131072, 262144, 524288, 1048576, 2097152, 4193280, 4194304, 8388608, 16777216, 33553408], var.storage_mb)
    error_message = "storage_mb must be a supported size, e.g. 32768, 65536, 131072."
  }
}

variable "zone" {
  type        = string
  description = "Availability zone of the primary server. Null = Azure picks one."
  default     = null
}

variable "administrator_login" {
  type        = string
  description = "Admin login for password authentication. Its generated password goes to Key Vault (key_vault_id)."
  default     = "psqladmin"

  validation {
    condition     = can(regex("^[a-z][a-z0-9_]{0,62}$", var.administrator_login)) && !contains(["azure_superuser", "azure_pg_admin", "admin", "administrator", "root", "guest", "public"], var.administrator_login) && !startswith(var.administrator_login, "pg_")
    error_message = "administrator_login must be 1-63 lowercase letters, digits or underscores, start with a letter, and not be reserved (admin, root, pg_*, azure_*)."
  }
}

variable "key_vault_id" {
  type        = string
  description = "Key Vault that stores the generated admin password (security/key-vault: terraform output -raw key_vault_id). The caller needs Key Vault Secrets Officer on it. Null = the password only lives in Terraform state."
  default     = null
}

variable "entra_admin_object_id" {
  type        = string
  description = "Object ID of an Entra ID admin (user, group or service principal). Null = no Entra admin (password auth only until you add one)."
  default     = null
}

variable "entra_admin_name" {
  type        = string
  description = "Display name (UPN for users) of the Entra admin; it becomes the PostgreSQL role name."
  default     = null

  validation {
    condition     = var.entra_admin_object_id == null || var.entra_admin_name != null
    error_message = "Set entra_admin_name together with entra_admin_object_id."
  }
}

variable "entra_admin_principal_type" {
  type        = string
  description = "Type of the Entra admin: User, Group or ServicePrincipal."
  default     = "Group"

  validation {
    condition     = contains(["User", "Group", "ServicePrincipal"], var.entra_admin_principal_type)
    error_message = "entra_admin_principal_type must be User, Group or ServicePrincipal."
  }
}

variable "server_configurations" {
  type        = map(string)
  description = "Server parameters (name => value). Defaults enforce TLS 1.2+ and log connections for auditing."
  default = {
    require_secure_transport     = "on"
    ssl_min_protocol_version     = "TLSv1.2"
    log_connections              = "on"
    log_disconnections           = "on"
    log_checkpoints              = "on"
    "connection_throttle.enable" = "on"
  }
}

variable "databases" {
  type        = list(string)
  description = "Databases to create (UTF8, en_US.utf8)."
  default     = ["appdb"]

  validation {
    condition     = alltrue([for d in var.databases : can(regex("^[a-z_][a-z0-9_]{0,62}$", d))])
    error_message = "Database names must be 1-63 lowercase letters, digits or underscores, not starting with a digit."
  }
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
variable "network_mode" {
  type        = string
  description = "public: public endpoint limited by firewall_rules. private: VNet integration in a delegated subnet, no public endpoint (cannot be changed after creation)."
  default     = "public"

  validation {
    condition     = contains(["public", "private"], var.network_mode)
    error_message = "network_mode must be public or private."
  }
}

variable "firewall_rules" {
  type = map(object({
    start_ip_address = string
    end_ip_address   = string
  }))
  description = "Public mode: firewall rules keyed by name, e.g. { office = { start_ip_address = \"203.0.113.10\", end_ip_address = \"203.0.113.10\" } }. Empty = nobody from the internet."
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
  description = "Public mode: add the 0.0.0.0 rule that lets every Azure service (any tenant) connect. Prefer private mode."
  default     = false
}

variable "delegated_subnet_id" {
  type        = string
  description = "Private mode: empty subnet delegated to Microsoft.DBforPostgreSQL/flexibleServers (foundation/vnet subnet with that delegation)."
  default     = null

  validation {
    condition     = var.network_mode != "private" || var.delegated_subnet_id != null
    error_message = "delegated_subnet_id is required when network_mode = \"private\"."
  }
}

variable "virtual_network_id" {
  type        = string
  description = "Private mode: VNet to link the private DNS zone to (foundation/vnet: terraform output -raw vnet_id). Not needed when private_dns_zone_id is given."
  default     = null

  validation {
    condition     = var.network_mode != "private" || var.private_dns_zone_id != null || var.virtual_network_id != null
    error_message = "Private mode needs virtual_network_id (to create and link a DNS zone) or an existing private_dns_zone_id."
  }
}

variable "private_dns_zone_id" {
  type        = string
  description = "Private mode: existing private DNS zone ending in .postgres.database.azure.com, already linked to the VNet. Null = create <server>.private.postgres.database.azure.com."
  default     = null
}

# ---------------------------------------------------------------------------
# Backup, HA and protection
# ---------------------------------------------------------------------------
variable "backup_retention_days" {
  type        = number
  description = "Point-in-time restore window in days."
  default     = 7

  validation {
    condition     = var.backup_retention_days >= 7 && var.backup_retention_days <= 35
    error_message = "backup_retention_days must be between 7 and 35."
  }
}

variable "geo_redundant_backup_enabled" {
  type        = bool
  description = "Copy backups to the paired region for geo-restore (doubles backup storage cost; cannot be changed after creation)."
  default     = false
}

variable "enable_high_availability" {
  type        = bool
  description = "Zone-redundant HA with a hot standby in another zone (doubles compute and storage cost). Not available on Burstable SKUs."
  default     = false

  validation {
    condition     = !var.enable_high_availability || !startswith(var.sku_name, "B_")
    error_message = "High availability is not supported on Burstable (B_) SKUs; pick a GP_ or MO_ SKU."
  }
}

variable "standby_availability_zone" {
  type        = string
  description = "Zone of the HA standby. Null = Azure picks one."
  default     = null
}

variable "enable_delete_lock" {
  type        = bool
  description = "Put a CanNotDelete management lock on the server. Off for easy cleanup; turn on for production."
  default     = false
}
