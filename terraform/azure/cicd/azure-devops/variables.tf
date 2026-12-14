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
  description = "Azure region of the pipeline managed identity."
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-cicd\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Azure DevOps organization and project
# ---------------------------------------------------------------------------
variable "azure_devops_org_url" {
  type        = string
  description = "Azure DevOps organization URL, for example https://dev.azure.com/my-org. The PAT is read from the AZDO_PERSONAL_ACCESS_TOKEN environment variable."

  validation {
    condition     = can(regex("^https://(dev\\.azure\\.com/[^/]+|[^./]+\\.visualstudio\\.com)/?$", var.azure_devops_org_url))
    error_message = "azure_devops_org_url must look like https://dev.azure.com/<org> or https://<org>.visualstudio.com."
  }
}

variable "devops_project_name" {
  type        = string
  description = "Azure DevOps project name. null = var.project."
  default     = null
}

variable "work_item_template" {
  type        = string
  description = "Process template of the project: Agile, Basic, Scrum or CMMI."
  default     = "Agile"

  validation {
    condition     = contains(["Agile", "Basic", "Scrum", "CMMI"], var.work_item_template)
    error_message = "work_item_template must be Agile, Basic, Scrum or CMMI."
  }
}

variable "project_features" {
  type        = map(string)
  description = "Project features to turn on or off (boards, repositories, pipelines, testplans, artifacts = enabled / disabled). Test Plans is a paid feature, so it is off."
  default = {
    testplans = "disabled"
  }

  validation {
    condition     = alltrue([for k, v in var.project_features : contains(["boards", "repositories", "pipelines", "testplans", "artifacts"], k) && contains(["enabled", "disabled"], v)])
    error_message = "project_features keys must be boards, repositories, pipelines, testplans or artifacts, with value enabled or disabled."
  }
}

# ---------------------------------------------------------------------------
# Source repository
# ---------------------------------------------------------------------------
variable "repository_source" {
  type        = string
  description = "azure_repos = create an Azure Repos Git repository (with branch policies); github = use an existing GitHub repository through a GitHub service connection."
  default     = "azure_repos"

  validation {
    condition     = contains(["azure_repos", "github"], var.repository_source)
    error_message = "repository_source must be azure_repos or github."
  }
}

variable "repository_name" {
  type        = string
  description = "Name of the Azure Repos repository (azure_repos)."
  default     = "app"
}

variable "default_branch" {
  type        = string
  description = "Default branch: pipelines are built from it, branch policies protect it, and only it may deploy to approval environments."
  default     = "main"
}

variable "github_repository" {
  type        = string
  description = "GitHub repository as <owner>/<name> (github only)."
  default     = null

  validation {
    condition     = var.repository_source != "github" || can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", coalesce(var.github_repository, "-")))
    error_message = "github_repository (<owner>/<name>) is required when repository_source = \"github\"."
  }
}

variable "github_personal_access_token" {
  type        = string
  description = "GitHub fine-grained PAT for the GitHub service connection (github only). Pass it with TF_VAR_github_personal_access_token; never put it in a file. It is stored in state."
  default     = null
  sensitive   = true

  validation {
    condition     = var.repository_source != "github" || var.github_personal_access_token != null
    error_message = "github_personal_access_token is required when repository_source = \"github\"."
  }
}

variable "min_reviewers" {
  type        = number
  description = "Reviewers required on pull requests into the default branch (Azure Repos). 2 for teams; a one-person practice organization needs 1 plus allow_self_approval = true."
  default     = 2

  validation {
    condition     = var.min_reviewers >= 1 && var.min_reviewers <= 10
    error_message = "min_reviewers must be between 1 and 10."
  }
}

variable "allow_self_approval" {
  type        = bool
  description = "Let the author approve their own pull request and the person who queued a run approve its deployment. Keep false for teams; true only for a one-person practice organization."
  default     = false
}

# ---------------------------------------------------------------------------
# Pipelines
# ---------------------------------------------------------------------------
variable "pipeline_name_prefix" {
  type        = string
  description = "Pipelines are named <prefix>-ci and <prefix>-cd. pipelines/azure-pipelines-cd.yml refers to <prefix>-ci by name (resources.pipelines.source), so change both together."
  default     = "app"
}

variable "service_connection_name" {
  type        = string
  description = "Name of the Azure Resource Manager service connection. The YAML files use it as azureServiceConnection, so change both together."
  default     = "azure-arm"
}

variable "variable_group_name" {
  type        = string
  description = "Name of the variable group the YAML files load (- group: ...), so change both together."
  default     = "pipeline-settings"
}

variable "image_repository" {
  type        = string
  description = "Container image repository name in ACR (IMAGE_REPOSITORY pipeline variable)."
  default     = "app"
}

variable "kubernetes_namespace" {
  type        = string
  description = "AKS namespace the CD pipeline deploys to (K8S_NAMESPACE pipeline variable); the dev stage appends -dev."
  default     = "app"
}

variable "extra_pipeline_variables" {
  type        = map(string)
  description = "More non-secret variables for the variable group. Secrets belong in Key Vault, not here."
  default     = {}
}

variable "environments" {
  type = map(object({
    description      = optional(string, "")
    require_approval = optional(bool, false)
  }))
  description = "Azure DevOps environments keyed by name. The CD YAML deploys to dev, then prod. require_approval adds an approval check and a default-branch-only check."
  default = {
    dev  = { description = "Development: deploys automatically" }
    prod = { description = "Production: needs approval", require_approval = true }
  }
}

variable "approver_ids" {
  type        = list(string)
  description = "Azure DevOps user or group IDs that approve deployments. Empty = the project's Project Administrators group."
  default     = []
}

variable "approval_timeout_minutes" {
  type        = number
  description = "Minutes an approval waits before the deployment fails (max 43200 = 30 days)."
  default     = 1440

  validation {
    condition     = var.approval_timeout_minutes >= 1 && var.approval_timeout_minutes <= 43200
    error_message = "approval_timeout_minutes must be between 1 and 43200."
  }
}

# ---------------------------------------------------------------------------
# Deploy targets (each grants the pipeline identity a least-privilege role)
# ---------------------------------------------------------------------------
variable "acr_id" {
  type        = string
  description = "Container registry ID (storage/acr output acr_id). Grants AcrPush and sets ACR_NAME / ACR_LOGIN_SERVER. null = none."
  default     = null

  validation {
    condition     = var.acr_id == null || can(regex("(?i)/providers/Microsoft.ContainerRegistry/registries/[^/]+$", coalesce(var.acr_id, "-")))
    error_message = "acr_id must be a container registry resource ID."
  }
}

variable "app_service_id" {
  type        = string
  description = "Linux web app ID (compute/app-service output web_app_id). Grants Website Contributor on the app and sets APP_SERVICE_NAME / APP_SERVICE_RESOURCE_GROUP. null = none."
  default     = null

  validation {
    condition     = var.app_service_id == null || can(regex("(?i)/providers/Microsoft.Web/sites/[^/]+$", coalesce(var.app_service_id, "-")))
    error_message = "app_service_id must be a Microsoft.Web/sites resource ID."
  }
}

variable "aks_cluster_id" {
  type        = string
  description = "AKS cluster ID (compute/aks output cluster_id). Grants Cluster User + RBAC Writer and sets AKS_CLUSTER_NAME / AKS_RESOURCE_GROUP. null = none."
  default     = null

  validation {
    condition     = var.aks_cluster_id == null || can(regex("(?i)/providers/Microsoft.ContainerService/managedClusters/[^/]+$", coalesce(var.aks_cluster_id, "-")))
    error_message = "aks_cluster_id must be an AKS cluster resource ID."
  }
}

variable "role_assignments" {
  type = map(object({
    scope = string
    role  = string
  }))
  description = "More Azure roles for the pipeline identity, keyed by label (for example Reader on a resource group). Owner and User Access Administrator are refused."
  default     = {}

  validation {
    condition     = alltrue([for a in values(var.role_assignments) : !contains(["Owner", "User Access Administrator", "Role Based Access Control Administrator"], a.role)])
    error_message = "The pipeline identity must not get Owner, User Access Administrator or Role Based Access Control Administrator."
  }
}
