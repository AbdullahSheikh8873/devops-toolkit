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
  description = "Azure region for the managed identity (and the resource group, if created)."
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
  default     = ["Microsoft.ManagedIdentity"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-identity\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Managed identity and role assignments
# ---------------------------------------------------------------------------
variable "identity_name" {
  type        = string
  description = "Role of the user-assigned managed identity, used in its name: id-<project>-<environment>-<identity_name>."
  default     = "app"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,40}$", var.identity_name))
    error_message = "identity_name must be 1-41 lowercase letters, digits and hyphens."
  }
}

variable "role_assignments" {
  type = list(object({
    scope                = string
    role_definition_name = string
    principal_id         = optional(string)
    principal_type       = optional(string)
    description          = optional(string)
  }))
  description = "Role assignments to create. principal_id null = the managed identity of this folder. principal_type (User, Group, ServicePrincipal) avoids replication-delay errors for new principals. Scopes come from other folders, e.g. terraform output -json resource_group_ids."
  default     = []

  validation {
    condition     = alltrue([for ra in var.role_assignments : startswith(ra.scope, "/subscriptions/") || startswith(ra.scope, "/providers/Microsoft.Management/managementGroups/")])
    error_message = "Every scope must be a full Azure resource ID (/subscriptions/... or a management group ID)."
  }

  validation {
    condition     = alltrue([for ra in var.role_assignments : ra.principal_type == null || contains(["User", "Group", "ServicePrincipal"], coalesce(ra.principal_type, "User"))])
    error_message = "principal_type must be User, Group or ServicePrincipal."
  }

  validation {
    condition     = length(var.role_assignments) == length(distinct([for ra in var.role_assignments : "${lower(ra.scope)}|${ra.role_definition_name}|${coalesce(ra.principal_id, "identity")}"]))
    error_message = "role_assignments must not contain the same scope + role + principal twice."
  }
}

# ---------------------------------------------------------------------------
# Custom role definition example
# ---------------------------------------------------------------------------
variable "create_custom_role" {
  type        = bool
  description = "Create the example custom role \"VM Operator (<project>-<environment>)\" (read, start, restart, deallocate VMs) scoped to the resource group, and assign it to the managed identity."
  default     = true
}

variable "custom_role_actions" {
  type        = list(string)
  description = "Actions allowed by the custom role. Keep it narrow: no wildcards on write/delete."
  default = [
    "Microsoft.Compute/virtualMachines/read",
    "Microsoft.Compute/virtualMachines/instanceView/read",
    "Microsoft.Compute/virtualMachines/start/action",
    "Microsoft.Compute/virtualMachines/restart/action",
    "Microsoft.Compute/virtualMachines/deallocate/action",
    "Microsoft.Compute/virtualMachines/powerOff/action",
  ]

  validation {
    condition     = length(var.custom_role_actions) > 0 && !contains(var.custom_role_actions, "*")
    error_message = "custom_role_actions must not be empty and must not contain \"*\"."
  }
}

# ---------------------------------------------------------------------------
# Federated credentials on the managed identity (e.g. AKS workload identity)
# ---------------------------------------------------------------------------
variable "identity_federated_credentials" {
  type = map(object({
    issuer   = string
    subject  = string
    audience = optional(list(string), ["api://AzureADTokenExchange"])
  }))
  description = "Federated identity credentials on the managed identity, keyed by name. Example for AKS workload identity: issuer = the cluster oidc_issuer_url, subject = \"system:serviceaccount:<namespace>:<service account>\"."
  default     = {}

  validation {
    condition     = alltrue([for k in keys(var.identity_federated_credentials) : can(regex("^[a-zA-Z0-9][a-zA-Z0-9_-]{2,119}$", k))])
    error_message = "Federated credential names must be 3-120 chars: letters, digits, hyphens and underscores, starting with a letter or digit."
  }
}

# ---------------------------------------------------------------------------
# GitHub Actions OIDC (Entra app registration)
# ---------------------------------------------------------------------------
variable "enable_github_oidc" {
  type        = bool
  description = "Create an Entra app registration + service principal that GitHub Actions can sign in as with OIDC (no client secret). Needs the Entra Application Developer role or higher."
  default     = false
}

variable "github_org" {
  type        = string
  description = "GitHub organization or user that owns the repository (case-sensitive in the token subject)."
  default     = null

  validation {
    condition     = !var.enable_github_oidc || var.github_org != null
    error_message = "github_org is required when enable_github_oidc = true."
  }
}

variable "github_repo" {
  type        = string
  description = "GitHub repository name, without the organization."
  default     = null

  validation {
    condition     = !var.enable_github_oidc || var.github_repo != null
    error_message = "github_repo is required when enable_github_oidc = true."
  }
}

variable "github_branches" {
  type        = list(string)
  description = "Branches whose workflows may sign in (subject repo:<org>/<repo>:ref:refs/heads/<branch>)."
  default     = ["main"]
}

variable "github_environments" {
  type        = list(string)
  description = "GitHub environments whose jobs may sign in (subject repo:<org>/<repo>:environment:<name>). Jobs that use an environment present this subject instead of the branch one."
  default     = []
}

variable "github_allow_pull_requests" {
  type        = bool
  description = "Let pull_request workflows sign in (subject repo:<org>/<repo>:pull_request). Only grant them read-only roles."
  default     = false
}

variable "github_role_assignments" {
  type = list(object({
    scope                = string
    role_definition_name = string
  }))
  description = "Roles for the GitHub Actions service principal, e.g. Contributor on one resource group. Keep scopes as narrow as possible."
  default     = []

  validation {
    condition     = alltrue([for ra in var.github_role_assignments : startswith(ra.scope, "/subscriptions/")])
    error_message = "Every scope must be a full Azure resource ID starting with /subscriptions/."
  }
}

variable "add_github_subjects_to_identity" {
  type        = bool
  description = "Also trust the same GitHub subjects on the managed identity, so workflows can sign in as the identity instead (needs only Azure RBAC, no Entra role)."
  default     = false

  validation {
    condition     = !var.add_github_subjects_to_identity || (var.github_org != null && var.github_repo != null)
    error_message = "github_org and github_repo are required when add_github_subjects_to_identity = true."
  }
}
