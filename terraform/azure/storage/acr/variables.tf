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
  description = "Azure region of the container registry (the home replica)."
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
  default     = ["Microsoft.ContainerRegistry"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-acr\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Registry
# ---------------------------------------------------------------------------
variable "registry_name" {
  type        = string
  description = "Exact registry name (globally unique, 5-50 letters and digits). Null = \"cr<project><environment><random>\"."
  default     = null

  validation {
    condition     = var.registry_name == null || can(regex("^[a-zA-Z0-9]{5,50}$", var.registry_name))
    error_message = "registry_name must be 5-50 letters and digits."
  }
}

variable "sku" {
  type        = string
  description = "Registry tier. Basic (~$5/month, 10 GiB) is enough to practice; Standard (~$20, 100 GiB); Premium (~$50, 500 GiB) adds geo-replication, private endpoints, zone redundancy and retention policies."
  default     = "Basic"

  validation {
    condition     = contains(["Basic", "Standard", "Premium"], var.sku)
    error_message = "sku must be Basic, Standard or Premium."
  }
}

variable "georeplication_locations" {
  type        = list(string)
  description = "Premium only: extra regions holding a replica (not the home location), e.g. [\"westus2\"]. Each replica bills another Premium unit."
  default     = []

  validation {
    condition     = length(var.georeplication_locations) == 0 || var.sku == "Premium"
    error_message = "georeplication_locations needs sku = \"Premium\"."
  }

  validation {
    condition     = !contains(var.georeplication_locations, var.location)
    error_message = "georeplication_locations must not contain the registry's home location."
  }
}

variable "global_endpoint_routing_enabled" {
  type        = bool
  description = "Premium geo-replicas: route requests through the global endpoint to the closest replica (required attribute of every georeplications block in azurerm 5.x)."
  default     = true
}

variable "zone_redundancy_enabled" {
  type        = bool
  description = "Premium only: spread the registry (and its replicas) across availability zones. Cannot be changed after creation."
  default     = false
}

variable "retention_policy_in_days" {
  type        = number
  description = "Premium only: days before untagged manifests are deleted. Basic/Standard: clean up with az acr run --cmd \"acr purge ...\" (see README)."
  default     = 7

  validation {
    condition     = var.retention_policy_in_days >= 0 && var.retention_policy_in_days <= 365
    error_message = "retention_policy_in_days must be between 0 and 365."
  }
}

# ---------------------------------------------------------------------------
# Access
# ---------------------------------------------------------------------------
variable "acr_pull_principal_ids" {
  type        = list(string)
  description = "Principal (object) IDs that get AcrPull, e.g. an App Service or Container App identity. AKS grants its kubelet AcrPull itself (compute/aks acr_id)."
  default     = []
}

variable "acr_push_principal_ids" {
  type        = list(string)
  description = "Principal (object) IDs that get AcrPush, e.g. the CI identity (foundation/rbac-identity github_service_principal_object_id, or the cicd/azure-devops pipeline identity)."
  default     = []
}
