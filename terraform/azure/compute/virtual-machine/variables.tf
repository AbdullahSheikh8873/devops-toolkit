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
  description = "Azure region of the VM (must match the subnet's VNet region)."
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
  default     = ["Microsoft.Compute", "Microsoft.Network"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-vm\"."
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
  description = "Subnet for the VM's NIC. From foundation/vnet: terraform output -json subnet_ids | jq -r .app"

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.Network/virtualNetworks/[^/]+/subnets/[^/]+$", var.subnet_id))
    error_message = "subnet_id must be a full subnet resource ID."
  }
}

variable "enable_public_ip" {
  type        = bool
  description = "Give the VM a static Standard public IP (~$3.65/month). Off = private only: reach it through Azure Bastion, a VPN or a load balancer."
  default     = false
}

variable "network_security_group_id" {
  type        = string
  description = "Optional NSG to associate with the NIC (subnet-level NSGs from foundation/nsg apply anyway): terraform output -json nsg_ids | jq -r .web"
  default     = null
}

# ---------------------------------------------------------------------------
# Virtual machine
# ---------------------------------------------------------------------------
variable "vm_name" {
  type        = string
  description = "Role of the VM, used in its name: vm-<project>-<environment>-<vm_name>."
  default     = "web01"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,20}$", var.vm_name))
    error_message = "vm_name must be 1-21 lowercase letters, digits and hyphens."
  }
}

variable "vm_size" {
  type        = string
  description = "VM size. Standard_B2ats_v2 (2 vCPU, 1 GiB, B-series v2) is the cheapest general-purpose size and replaces the retiring Standard_B1s."
  default     = "Standard_B2ats_v2"
}

variable "zone" {
  type        = string
  description = "Availability zone (\"1\", \"2\" or \"3\"). Null = no zone."
  default     = null

  validation {
    condition     = var.zone == null || contains(["1", "2", "3"], coalesce(var.zone, "1"))
    error_message = "zone must be \"1\", \"2\", \"3\" or null."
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
  description = "Marketplace image. Default: Canonical Ubuntu Server 24.04 LTS (Gen2). List others with: az vm image list --publisher Canonical --all -o table"
  default = {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}

variable "os_disk_size_gb" {
  type        = number
  description = "OS disk size in GiB (the Ubuntu image needs at least 30)."
  default     = 30

  validation {
    condition     = var.os_disk_size_gb >= 30 && var.os_disk_size_gb <= 4095
    error_message = "os_disk_size_gb must be between 30 and 4095."
  }
}

variable "os_disk_storage_account_type" {
  type        = string
  description = "OS disk type. Standard_LRS (HDD) is the cheapest; StandardSSD_LRS or Premium_LRS for real workloads."
  default     = "Standard_LRS"

  validation {
    condition     = contains(["Standard_LRS", "StandardSSD_LRS", "StandardSSD_ZRS", "Premium_LRS", "Premium_ZRS"], var.os_disk_storage_account_type)
    error_message = "os_disk_storage_account_type must be Standard_LRS, StandardSSD_LRS, StandardSSD_ZRS, Premium_LRS or Premium_ZRS."
  }
}

variable "encryption_at_host_enabled" {
  type        = bool
  description = "Encrypt temp disk and disk caches on the host too. Needs a one-time feature registration: az feature register --namespace Microsoft.Compute --name EncryptionAtHost"
  default     = false
}

variable "disk_encryption_set_id" {
  type        = string
  description = "Disk Encryption Set ID for customer-managed keys. Null = platform-managed keys (disks are always encrypted at rest)."
  default     = null
}

variable "trusted_launch_enabled" {
  type        = bool
  description = "Secure Boot + vTPM (Trusted Launch). Needs a Gen2 image and a size that supports it (B2ats_v2 and the default Ubuntu image do)."
  default     = true
}

variable "patch_mode" {
  type        = string
  description = "Guest OS patching: ImageDefault (unattended-upgrades in the image) or AutomaticByPlatform (Azure-orchestrated)."
  default     = "ImageDefault"

  validation {
    condition     = contains(["ImageDefault", "AutomaticByPlatform"], var.patch_mode)
    error_message = "patch_mode must be ImageDefault or AutomaticByPlatform."
  }
}

variable "user_assigned_identity_ids" {
  type        = list(string)
  description = "User-assigned managed identities to attach in addition to the system-assigned one (e.g. from foundation/rbac-identity: terraform output -raw identity_id)."
  default     = []
}

variable "enable_nginx_demo" {
  type        = bool
  description = "Install nginx with a demo page through cloud-init. Needs outbound internet (public IP or NAT Gateway) for the package download."
  default     = true
}

variable "custom_data" {
  type        = string
  description = "Your own cloud-init / shell script (plain text, base64-encoded by Terraform). Overrides enable_nginx_demo. Changing it replaces the VM."
  default     = null
}
