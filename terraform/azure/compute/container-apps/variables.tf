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
  description = "Azure region of the Container Apps environment."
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
  default     = ["Microsoft.App", "Microsoft.OperationalInsights", "Microsoft.ManagedIdentity"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-ca\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Environment
# ---------------------------------------------------------------------------
variable "log_analytics_workspace_id" {
  type        = string
  description = "Existing Log Analytics workspace for the environment's logs (e.g. from monitoring/log-analytics-monitor). Null = create one here."
  default     = null
}

variable "log_retention_days" {
  type        = number
  description = "Retention of the Log Analytics workspace created here (30 days is included in the price)."
  default     = 30

  validation {
    condition     = var.log_retention_days >= 30 && var.log_retention_days <= 730
    error_message = "log_retention_days must be between 30 and 730."
  }
}

variable "infrastructure_subnet_id" {
  type        = string
  description = "Subnet (/27 or larger, delegated to Microsoft.App/environments) to run the environment in your VNet. Null = Azure-managed network."
  default     = null
}

variable "internal_load_balancer_enabled" {
  type        = bool
  description = "Only reachable from the VNet (needs infrastructure_subnet_id)."
  default     = false

  validation {
    condition     = !var.internal_load_balancer_enabled || var.infrastructure_subnet_id != null
    error_message = "internal_load_balancer_enabled needs infrastructure_subnet_id."
  }
}

# ---------------------------------------------------------------------------
# Container app
# ---------------------------------------------------------------------------
variable "app_name" {
  type        = string
  description = "Role of the container app, used in its name: ca-<project>-<environment>-<app_name> (max 32 chars in total)."
  default     = "web"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,14}$", var.app_name))
    error_message = "app_name must be 1-15 lowercase letters, digits and hyphens."
  }
}

variable "container_image" {
  type        = string
  description = "Container image. Default: Microsoft's quickstart image (listens on port 80). ACR images look like <acr>.azurecr.io/app:1.0."
  default     = "mcr.microsoft.com/k8se/quickstart:latest"
}

variable "target_port" {
  type        = number
  description = "Port the container listens on."
  default     = 80

  validation {
    condition     = var.target_port >= 1 && var.target_port <= 65535
    error_message = "target_port must be between 1 and 65535."
  }
}

variable "cpu" {
  type        = number
  description = "vCPU per replica (Consumption: 0.25-4 in 0.25 steps; memory must be 2 GiB per vCPU)."
  default     = 0.25
}

variable "memory" {
  type        = string
  description = "Memory per replica, matching cpu (0.25 -> 0.5Gi, 0.5 -> 1Gi, 1 -> 2Gi, ...)."
  default     = "0.5Gi"

  validation {
    condition     = can(regex("^[0-9.]+Gi$", var.memory))
    error_message = "memory must look like 0.5Gi or 2Gi."
  }
}

variable "min_replicas" {
  type        = number
  description = "Minimum replicas. 0 = scale to zero when idle (no cost, cold start on the next request)."
  default     = 0

  validation {
    condition     = var.min_replicas >= 0 && var.min_replicas <= 1000
    error_message = "min_replicas must be between 0 and 1000."
  }
}

variable "max_replicas" {
  type        = number
  description = "Maximum replicas (caps the bill)."
  default     = 3

  validation {
    condition     = var.max_replicas >= 1 && var.max_replicas <= 1000
    error_message = "max_replicas must be between 1 and 1000."
  }
}

variable "http_concurrent_requests" {
  type        = number
  description = "Concurrent HTTP requests per replica before the HTTP scale rule adds a replica."
  default     = 50

  validation {
    condition     = var.http_concurrent_requests >= 1
    error_message = "http_concurrent_requests must be at least 1."
  }
}

variable "external_ingress" {
  type        = bool
  description = "Expose the app on a public HTTPS endpoint (true) or only inside the environment (false)."
  default     = true
}

variable "ingress_allowed_cidrs" {
  type        = list(string)
  description = "If set, only these CIDRs may reach the ingress (everything else is denied)."
  default     = []

  validation {
    condition     = alltrue([for c in var.ingress_allowed_cidrs : can(cidrnetmask(c))])
    error_message = "ingress_allowed_cidrs must contain IPv4 CIDRs."
  }
}

variable "health_probe_path" {
  type        = string
  description = "HTTP path for the liveness and readiness probes."
  default     = "/"
}

variable "env" {
  type        = map(string)
  description = "Plain environment variables for the container (no secrets)."
  default     = {}
}

variable "acr_id" {
  type        = string
  description = "Azure Container Registry ID to pull container_image from with the app's user-assigned identity (AcrPull). Null = public image."
  default     = null
}
