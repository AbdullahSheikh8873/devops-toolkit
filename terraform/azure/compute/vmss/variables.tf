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
  description = "Azure region of the scale set (must match the subnet's VNet region)."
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
  description = "Azure Resource Providers to register on plan/apply. Microsoft.Insights is needed for the autoscale setting. Set to [] if they are already registered or you lack permission."
  default     = ["Microsoft.Compute", "Microsoft.Network", "Microsoft.Insights"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-vmss\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
variable "subnet_id" {
  type        = string
  description = "Subnet for the instances. From foundation/vnet: terraform output -json subnet_ids | jq -r .app"

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.Network/virtualNetworks/[^/]+/subnets/[^/]+$", var.subnet_id))
    error_message = "subnet_id must be a full subnet resource ID."
  }
}

variable "network_security_group_id" {
  type        = string
  description = "Optional NSG on the instances' NICs (subnet NSGs from foundation/nsg apply anyway)."
  default     = null
}

variable "load_balancer_backend_address_pool_ids" {
  type        = list(string)
  description = "Load balancer backend pools to join (e.g. from networking/load-balancer). Empty = no load balancer."
  default     = []
}

variable "health_probe_id" {
  type        = string
  description = "Load balancer health probe for rolling upgrades (Uniform only). Null = the Application Health extension decides instance health."
  default     = null
}

# ---------------------------------------------------------------------------
# Scale set
# ---------------------------------------------------------------------------
variable "orchestration_mode" {
  type        = string
  description = "Uniform (identical instances, automatic OS upgrades, LB probe support) or Flexible (mix VM sizes, standard VM APIs, Microsoft's recommended mode for new workloads)."
  default     = "Uniform"

  validation {
    condition     = contains(["Uniform", "Flexible"], var.orchestration_mode)
    error_message = "orchestration_mode must be Uniform or Flexible."
  }
}

variable "name" {
  type        = string
  description = "Role of the scale set, used in its name: vmss-<project>-<environment>-<name>."
  default     = "web"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,20}$", var.name))
    error_message = "name must be 1-21 lowercase letters, digits and hyphens."
  }
}

variable "vm_size" {
  type        = string
  description = "Instance size. Standard_B2ats_v2 (2 vCPU, 1 GiB, B-series v2) is the cheapest general-purpose size and replaces the retiring Standard_B1s."
  default     = "Standard_B2ats_v2"
}

variable "zones" {
  type        = list(string)
  description = "Availability zones to spread instances over, e.g. [\"1\", \"2\", \"3\"]. Empty = regional (no zones)."
  default     = []

  validation {
    condition     = alltrue([for z in var.zones : contains(["1", "2", "3"], z)])
    error_message = "zones may only contain \"1\", \"2\" and \"3\"."
  }
}

variable "admin_username" {
  type        = string
  description = "Linux admin user name (SSH key login only)."
  default     = "azureuser"

  validation {
    condition     = can(regex("^[a-z_][a-z0-9_-]{0,31}$", var.admin_username)) && !contains(["root", "admin", "administrator", "test", "user"], var.admin_username)
    error_message = "admin_username must be a valid Linux user name and not a reserved one (root, admin, administrator, test, user)."
  }
}

variable "admin_ssh_public_key" {
  type        = string
  description = "SSH public key for admin_username (the file content, e.g. $(cat ~/.ssh/id_ed25519.pub)). Password login is disabled."

  validation {
    condition     = can(regex("^(ssh-rsa|ssh-ed25519|ecdsa-sha2-nistp(256|384|521)) [A-Za-z0-9+/=]+", var.admin_ssh_public_key))
    error_message = "admin_ssh_public_key must be an OpenSSH public key (ssh-ed25519, ssh-rsa or ecdsa-sha2-*)."
  }
}

variable "source_image" {
  type = object({
    publisher = string
    offer     = string
    sku       = string
    version   = string
  })
  description = "Marketplace image. Keep version = \"latest\" for automatic OS image upgrades. Default: Ubuntu Server 24.04 LTS (Gen2)."
  default = {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}

variable "os_disk_storage_account_type" {
  type        = string
  description = "OS disk type of every instance."
  default     = "Standard_LRS"

  validation {
    condition     = contains(["Standard_LRS", "StandardSSD_LRS", "StandardSSD_ZRS", "Premium_LRS", "Premium_ZRS"], var.os_disk_storage_account_type)
    error_message = "os_disk_storage_account_type must be Standard_LRS, StandardSSD_LRS, StandardSSD_ZRS, Premium_LRS or Premium_ZRS."
  }
}

variable "encryption_at_host_enabled" {
  type        = bool
  description = "Encrypt temp disks and caches on the host. Needs: az feature register --namespace Microsoft.Compute --name EncryptionAtHost"
  default     = false
}

variable "user_assigned_identity_ids" {
  type        = list(string)
  description = "User-assigned managed identities for the instances. Uniform also always gets a system-assigned identity; Flexible supports user-assigned identities only."
  default     = []
}

variable "enable_nginx_demo" {
  type        = bool
  description = "Install nginx with a demo page through cloud-init (the default health check probes it). Needs outbound internet: NAT Gateway, public IPs or a load balancer outbound rule."
  default     = true
}

variable "custom_data" {
  type        = string
  description = "Your own cloud-init / shell script (plain text). Overrides enable_nginx_demo. Make sure the health check still gets an answer."
  default     = null
}

# ---------------------------------------------------------------------------
# Health, upgrades and autoscale
# ---------------------------------------------------------------------------
variable "health_check" {
  type = object({
    protocol     = optional(string, "http")
    port         = optional(number, 80)
    request_path = optional(string, "/")
  })
  description = "Application Health extension settings. Rolling upgrades, automatic OS upgrades and instance repair use this signal."
  default     = {}

  validation {
    condition     = contains(["http", "https", "tcp"], var.health_check.protocol)
    error_message = "health_check.protocol must be http, https or tcp."
  }
}

variable "upgrade_mode" {
  type        = string
  description = "How model changes reach instances: Rolling (batches, health-gated), Automatic (all at once) or Manual."
  default     = "Rolling"

  validation {
    condition     = contains(["Rolling", "Automatic", "Manual"], var.upgrade_mode)
    error_message = "upgrade_mode must be Rolling, Automatic or Manual."
  }
}

variable "rolling_upgrade" {
  type = object({
    max_batch_instance_percent              = optional(number, 20)
    max_unhealthy_instance_percent          = optional(number, 20)
    max_unhealthy_upgraded_instance_percent = optional(number, 20)
    pause_time_between_batches              = optional(string, "PT0S")
  })
  description = "Rolling upgrade policy (used when upgrade_mode = Rolling). pause_time_between_batches is an ISO 8601 duration."
  default     = {}
}

variable "enable_automatic_os_upgrade" {
  type        = bool
  description = "Uniform only: roll out new OS image versions automatically, health-gated, with automatic rollback."
  default     = true
}

variable "enable_automatic_instance_repair" {
  type        = bool
  description = "Replace instances that report unhealthy for longer than the grace period. Off by default so a broken demo app does not cause a repair loop."
  default     = false
}

variable "autoscale" {
  type = object({
    minimum              = optional(number, 1)
    default              = optional(number, 1)
    maximum              = optional(number, 3)
    scale_out_cpu        = optional(number, 70)
    scale_in_cpu         = optional(number, 30)
    notification_emails  = optional(list(string), [])
    scale_out_cooldown   = optional(string, "PT5M")
    scale_in_cooldown    = optional(string, "PT10M")
    evaluation_window    = optional(string, "PT5M")
    scale_in_eval_window = optional(string, "PT10M")
  })
  description = "CPU-based autoscale: add one instance above scale_out_cpu % (average over evaluation_window), remove one below scale_in_cpu %."
  default     = {}

  validation {
    condition     = var.autoscale.minimum >= 0 && var.autoscale.minimum <= var.autoscale.default && var.autoscale.default <= var.autoscale.maximum && var.autoscale.maximum <= 100
    error_message = "autoscale must satisfy 0 <= minimum <= default <= maximum <= 100."
  }

  validation {
    condition     = var.autoscale.scale_in_cpu < var.autoscale.scale_out_cpu
    error_message = "autoscale.scale_in_cpu must be lower than scale_out_cpu, otherwise the scale set flaps."
  }
}
