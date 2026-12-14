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
  description = "Azure region of the resource group. Front Door itself is global."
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
  default     = ["Microsoft.Cdn"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-afd\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Profile
# ---------------------------------------------------------------------------
variable "sku_name" {
  type        = string
  description = "Front Door tier. Standard_AzureFrontDoor (~$35/month base) or Premium_AzureFrontDoor (~$330/month: managed WAF rule sets, bot protection, Private Link origins)."
  default     = "Standard_AzureFrontDoor"

  validation {
    condition     = contains(["Standard_AzureFrontDoor", "Premium_AzureFrontDoor"], var.sku_name)
    error_message = "sku_name must be Standard_AzureFrontDoor or Premium_AzureFrontDoor."
  }
}

variable "response_timeout_seconds" {
  type        = number
  description = "Seconds Front Door waits for the origin before returning 504."
  default     = 60

  validation {
    condition     = var.response_timeout_seconds >= 16 && var.response_timeout_seconds <= 240
    error_message = "response_timeout_seconds must be between 16 and 240."
  }
}

# ---------------------------------------------------------------------------
# Origin
# ---------------------------------------------------------------------------
variable "origin_name" {
  type        = string
  description = "Short name of the origin, used in origin and origin group names."
  default     = "web"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,30}$", var.origin_name))
    error_message = "origin_name must be 1-31 lowercase letters, digits and hyphens."
  }
}

variable "origin_host_name" {
  type        = string
  description = "Public host name of the origin, served over HTTPS with a valid certificate, e.g. app-acme-dev.azurewebsites.net (compute/app-service), a Container App FQDN or a storage static website host."
}

variable "origin_host_header" {
  type        = string
  description = "Host header sent to the origin. Null = origin_host_name (required for App Service and other multi-tenant origins)."
  default     = null
}

variable "health_probe_path" {
  type        = string
  description = "Path of the HTTPS HEAD health probe sent to the origin."
  default     = "/"

  validation {
    condition     = startswith(var.health_probe_path, "/")
    error_message = "health_probe_path must start with /."
  }
}

variable "health_probe_interval_in_seconds" {
  type        = number
  description = "Seconds between health probes from each Front Door edge (probes add origin traffic; keep it high for small origins)."
  default     = 120

  validation {
    condition     = var.health_probe_interval_in_seconds >= 5 && var.health_probe_interval_in_seconds <= 31536000
    error_message = "health_probe_interval_in_seconds must be at least 5."
  }
}

variable "enable_caching" {
  type        = bool
  description = "Cache responses at the edge (honours origin Cache-Control) and compress text content. Off = pure dynamic acceleration."
  default     = false
}

# ---------------------------------------------------------------------------
# Custom domain
# ---------------------------------------------------------------------------
variable "custom_domain_host_name" {
  type        = string
  description = "Optional custom domain, e.g. www.acme.com, served with a free Front Door managed certificate (TLS 1.2 minimum). Null = only the azurefd.net host name."
  default     = null
}

variable "dns_zone_id" {
  type        = string
  description = "Azure DNS zone of the custom domain (networking/dns-zone: terraform output -raw dns_zone_id). Set = this folder creates the _dnsauth TXT validation record and the CNAME. Null = create them at your DNS provider."
  default     = null

  validation {
    condition     = var.dns_zone_id == null || can(regex("(?i)/providers/Microsoft.Network/dnsZones/[^/]+$", var.dns_zone_id))
    error_message = "dns_zone_id must be the resource ID of a public Azure DNS zone."
  }

  validation {
    condition     = var.dns_zone_id == null || (var.custom_domain_host_name != null && endswith(coalesce(var.custom_domain_host_name, "-"), ".${element(split("/", coalesce(var.dns_zone_id, "x")), length(split("/", coalesce(var.dns_zone_id, "x"))) - 1)}"))
    error_message = "With dns_zone_id, custom_domain_host_name must be a subdomain of that zone (e.g. www.acme.com in acme.com); the zone apex cannot be a CNAME."
  }
}

# ---------------------------------------------------------------------------
# WAF
# ---------------------------------------------------------------------------
variable "enable_waf" {
  type        = bool
  description = "Attach a WAF policy to the endpoint and custom domain. Standard: rate-limit custom rule only. Premium: plus Microsoft Default Rule Set 2.1 and Bot Manager. Policy ~$5/month + $1 per rule + requests."
  default     = false
}

variable "waf_mode" {
  type        = string
  description = "WAF mode: Prevention blocks, Detection only logs."
  default     = "Prevention"

  validation {
    condition     = contains(["Prevention", "Detection"], var.waf_mode)
    error_message = "waf_mode must be Prevention or Detection."
  }
}

variable "waf_rate_limit_per_minute" {
  type        = number
  description = "Requests per minute from one client IP before the rate-limit rule blocks it."
  default     = 1000

  validation {
    condition     = var.waf_rate_limit_per_minute >= 10
    error_message = "waf_rate_limit_per_minute must be at least 10."
  }
}
