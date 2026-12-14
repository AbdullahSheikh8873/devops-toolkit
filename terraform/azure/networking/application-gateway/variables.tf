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
  description = "Azure region of the Application Gateway (same region as its VNet)."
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
  default     = ["Microsoft.Network", "Microsoft.ManagedIdentity"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-agw\"."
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
  description = "Dedicated Application Gateway subnet, /24 recommended (from foundation/vnet: terraform output -json subnet_ids | jq -r .AppGatewaySubnet)."
}

variable "zones" {
  type        = list(string)
  description = "Availability zones of the gateway and its public IP. [\"1\", \"2\", \"3\"] = zone-redundant (no extra charge for v2). Empty = no zone."
  default     = []

  validation {
    condition     = alltrue([for z in var.zones : contains(["1", "2", "3"], z)])
    error_message = "zones may only contain \"1\", \"2\" and \"3\"."
  }
}

variable "domain_name_label" {
  type        = string
  description = "Optional DNS label of the public IP: <label>.<location>.cloudapp.azure.com. Null = none."
  default     = null
}

# ---------------------------------------------------------------------------
# SKU and scaling
# ---------------------------------------------------------------------------
variable "enable_waf" {
  type        = bool
  description = "WAF_v2 tier with a WAF policy (Microsoft Default Rule Set 2.1 + Bot Manager). False = Standard_v2. WAF_v2 costs ~80% more."
  default     = false
}

variable "waf_mode" {
  type        = string
  description = "WAF policy mode: Prevention blocks matches, Detection only logs them (use it first to tune false positives)."
  default     = "Prevention"

  validation {
    condition     = contains(["Prevention", "Detection"], var.waf_mode)
    error_message = "waf_mode must be Prevention or Detection."
  }
}

variable "autoscale_min_capacity" {
  type        = number
  description = "Minimum capacity units. 0 is the cheapest (you still pay the fixed gateway hours); 2+ avoids cold scale-out for production."
  default     = 0

  validation {
    condition     = var.autoscale_min_capacity >= 0 && var.autoscale_min_capacity <= 100
    error_message = "autoscale_min_capacity must be between 0 and 100."
  }
}

variable "autoscale_max_capacity" {
  type        = number
  description = "Maximum capacity units (caps the bill under load)."
  default     = 2

  validation {
    condition     = var.autoscale_max_capacity >= 2 && var.autoscale_max_capacity <= 125
    error_message = "autoscale_max_capacity must be between 2 and 125."
  }
}

# ---------------------------------------------------------------------------
# Listeners
# ---------------------------------------------------------------------------
variable "listener_host_names" {
  type        = list(string)
  description = "Host names the listeners answer for (multi-site). Empty = basic listeners that accept any host."
  default     = []
}

variable "https_certificate_key_vault_secret_id" {
  type        = string
  description = "Versionless Key Vault secret ID of a PFX certificate (az keyvault certificate show --query sid, without the version). Set = HTTPS listener on 443 and HTTP 80 redirects to it. Null = HTTP only."
  default     = null

  validation {
    condition     = var.https_certificate_key_vault_secret_id == null || can(regex("^https://[a-zA-Z0-9-]+\\.vault\\.azure\\.net/secrets/", var.https_certificate_key_vault_secret_id))
    error_message = "https_certificate_key_vault_secret_id must look like https://<vault>.vault.azure.net/secrets/<name>."
  }
}

variable "key_vault_id" {
  type        = string
  description = "Key Vault holding the certificate (from security/key-vault: terraform output -raw key_vault_id). The gateway identity gets Key Vault Secrets User on it. Null = grant the role yourself."
  default     = null
}

# ---------------------------------------------------------------------------
# Backend
# ---------------------------------------------------------------------------
variable "backend_name" {
  type        = string
  description = "Short name of the backend, used in pool / settings / probe names."
  default     = "web"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,30}$", var.backend_name))
    error_message = "backend_name must be 1-31 lowercase letters, digits and hyphens."
  }
}

variable "backend_fqdns" {
  type        = list(string)
  description = "Backend host names, e.g. an App Service default host name (compute/app-service: app-acme-dev.azurewebsites.net)."
  default     = []
}

variable "backend_ip_addresses" {
  type        = list(string)
  description = "Backend IP addresses, e.g. VM private IPs (compute/virtual-machine: terraform output -raw private_ip) or an internal load balancer."
  default     = []

  validation {
    condition     = alltrue([for ip in var.backend_ip_addresses : can(cidrhost("${ip}/32", 0))])
    error_message = "backend_ip_addresses must contain IPv4 addresses."
  }
}

variable "backend_protocol" {
  type        = string
  description = "Protocol from the gateway to the backends (and of the health probe). Use Https for App Service backends."
  default     = "Http"

  validation {
    condition     = contains(["Http", "Https"], var.backend_protocol)
    error_message = "backend_protocol must be Http or Https."
  }
}

variable "backend_port" {
  type        = number
  description = "Backend port (80 for Http, 443 for Https backends)."
  default     = 80

  validation {
    condition     = var.backend_port >= 1 && var.backend_port <= 65535
    error_message = "backend_port must be between 1 and 65535."
  }
}

variable "pick_host_name_from_backend_address" {
  type        = bool
  description = "Send the backend FQDN as Host header (required for App Service / multi-tenant backends). False for VMs and IP backends."
  default     = false
}

variable "backend_request_timeout" {
  type        = number
  description = "Seconds the gateway waits for a backend response."
  default     = 30

  validation {
    condition     = var.backend_request_timeout >= 1 && var.backend_request_timeout <= 86400
    error_message = "backend_request_timeout must be between 1 and 86400 seconds."
  }
}

variable "health_probe_path" {
  type        = string
  description = "Path the health probe requests; 200-399 counts as healthy."
  default     = "/"

  validation {
    condition     = startswith(var.health_probe_path, "/")
    error_message = "health_probe_path must start with /."
  }
}
