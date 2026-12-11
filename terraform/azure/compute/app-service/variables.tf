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
  description = "Azure region of the App Service plan and web app."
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
  default     = ["Microsoft.Web"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-app\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# App Service plan and web app
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Role of the app, used in names: asp-/app-<project>-<environment>-<name>. The web app name must be globally unique (it becomes <name>.azurewebsites.net)."
  default     = "web"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,20}$", var.name))
    error_message = "name must be 1-21 lowercase letters, digits and hyphens."
  }
}

variable "sku_name" {
  type        = string
  description = "App Service plan SKU. B1 is the cheapest with Always On and VNet integration; deployment slots need S1, P0v3 or higher."
  default     = "B1"

  validation {
    condition     = contains(["F1", "B1", "B2", "B3", "S1", "S2", "S3", "P0v3", "P1v3", "P2v3", "P3v3", "P1mv3", "P2mv3", "P1v4", "P2v4", "P3v4"], var.sku_name)
    error_message = "sku_name must be one of: F1, B1-B3, S1-S3, P0v3-P3v3, P1mv3, P2mv3, P1v4-P3v4."
  }
}

variable "worker_count" {
  type        = number
  description = "Number of plan instances. Use 2+ (and zone redundancy on Premium) for production."
  default     = 1

  validation {
    condition     = var.worker_count >= 1 && var.worker_count <= 30
    error_message = "worker_count must be between 1 and 30."
  }
}

variable "runtime" {
  type = object({
    stack               = string
    version             = optional(string)
    docker_image_name   = optional(string)
    docker_registry_url = optional(string)
    java_server         = optional(string)
    java_server_version = optional(string)
  })
  description = "Runtime stack. stack = node, python, dotnet, java, php, go or docker. Code stacks need version (e.g. node \"22-lts\", python \"3.13\", dotnet \"9.0\", java \"21\"). docker needs docker_image_name (e.g. \"nginx:1.27\") and docker_registry_url (e.g. \"https://index.docker.io\" or \"https://<acr>.azurecr.io\"; with acr_id set, the image is pulled with the managed identity)."
  default = {
    stack   = "node"
    version = "22-lts"
  }

  validation {
    condition     = contains(["node", "python", "dotnet", "java", "php", "go", "docker"], var.runtime.stack)
    error_message = "runtime.stack must be node, python, dotnet, java, php, go or docker."
  }

  validation {
    condition     = var.runtime.stack == "docker" ? (var.runtime.docker_image_name != null && var.runtime.docker_registry_url != null) : var.runtime.version != null
    error_message = "docker needs docker_image_name and docker_registry_url; every other stack needs version."
  }
}

variable "app_command_line" {
  type        = string
  description = "Startup command (e.g. \"gunicorn --bind=0.0.0.0 app:app\"). Null = the stack default."
  default     = null
}

variable "app_settings" {
  type        = map(string)
  description = "App settings (environment variables). Do not put secrets here: use key_vault_references."
  default     = {}
}

variable "key_vault_references" {
  type        = map(string)
  description = "App settings resolved from Key Vault at runtime: setting name => versionless secret URI (https://<vault>.vault.azure.net/secrets/<name>). Needs key_vault_id for the role assignment."
  default     = {}

  validation {
    condition     = alltrue([for uri in values(var.key_vault_references) : can(regex("^https://[a-zA-Z0-9-]+\\.vault\\.azure\\.net/secrets/[a-zA-Z0-9-]+/?$", uri))])
    error_message = "key_vault_references values must be versionless secret URIs: https://<vault>.vault.azure.net/secrets/<name>."
  }
}

variable "key_vault_id" {
  type        = string
  description = "Key Vault (RBAC authorization) to grant Key Vault Secrets User on, for key_vault_references (from security/key-vault: terraform output -raw key_vault_id). Null = grant nothing."
  default     = null

  validation {
    condition     = var.key_vault_id != null || length(var.key_vault_references) == 0
    error_message = "key_vault_id is required when key_vault_references is set."
  }
}

variable "acr_id" {
  type        = string
  description = "Azure Container Registry ID to pull images from with the managed identity (AcrPull role). Only used with runtime.stack = docker."
  default     = null
}

variable "health_check_path" {
  type        = string
  description = "Path App Service probes on every instance; unhealthy instances are replaced. Null = no health check."
  default     = "/"
}

variable "auto_heal_enabled" {
  type        = bool
  description = "Recycle the app worker after 20 HTTP 5xx responses within 5 minutes (at most once every 5 minutes)."
  default     = true
}

variable "virtual_network_subnet_id" {
  type        = string
  description = "Subnet delegated to Microsoft.Web/serverFarms for outbound VNet integration (reach private endpoints / VMs). Null = no VNet integration."
  default     = null
}

variable "ip_restrictions" {
  type = list(object({
    name        = string
    priority    = number
    ip_address  = optional(string)
    service_tag = optional(string)
  }))
  description = "Inbound allow rules (CIDR or service tag, e.g. AzureFrontDoor.Backend). Empty = reachable from the internet. When set, everything else is denied."
  default     = []
}

variable "enable_staging_slot" {
  type        = bool
  description = "Create a \"staging\" deployment slot for zero-downtime swaps. Needs sku_name S1, P0v3 or higher."
  default     = false

  validation {
    condition     = !var.enable_staging_slot || !contains(["F1", "B1", "B2", "B3"], var.sku_name)
    error_message = "Deployment slots need a Standard or Premium plan (sku_name S1, P0v3 or higher)."
  }
}

variable "log_retention_days" {
  type        = number
  description = "Days the App Service HTTP logs (file system) are kept."
  default     = 7

  validation {
    condition     = var.log_retention_days >= 1 && var.log_retention_days <= 99
    error_message = "log_retention_days must be between 1 and 99."
  }
}
