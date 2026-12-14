data "azurerm_client_config" "current" {}

data "azurerm_subscription" "current" {}

locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  devops_project_name = coalesce(var.devops_project_name, var.project)
  use_azure_repos     = var.repository_source == "azure_repos"
  default_branch_ref  = "refs/heads/${var.default_branch}"

  # Resource IDs: /subscriptions/<sub>/resourceGroups/<rg>/providers/<type>/<name>
  acr_name = var.acr_id != null ? basename(var.acr_id) : null
  app_name = var.app_service_id != null ? basename(var.app_service_id) : null
  app_rg   = var.app_service_id != null ? split("/", var.app_service_id)[4] : null
  aks_name = var.aks_cluster_id != null ? basename(var.aks_cluster_id) : null
  aks_rg   = var.aks_cluster_id != null ? split("/", var.aks_cluster_id)[4] : null

  # Least-privilege roles for the pipeline identity, one per deploy target.
  role_assignments = merge(
    var.role_assignments,
    var.acr_id != null ? { acr-push = { scope = var.acr_id, role = "AcrPush" } } : {},
    var.app_service_id != null ? { app-deploy = { scope = var.app_service_id, role = "Website Contributor" } } : {},
    var.aks_cluster_id != null ? {
      aks-user   = { scope = var.aks_cluster_id, role = "Azure Kubernetes Service Cluster User Role" }
      aks-writer = { scope = var.aks_cluster_id, role = "Azure Kubernetes Service RBAC Writer" }
    } : {},
  )

  # Non-secret settings read by pipelines/azure-pipelines-*.yml.
  pipeline_variables = merge(
    {
      IMAGE_REPOSITORY = var.image_repository
      K8S_NAMESPACE    = var.kubernetes_namespace
    },
    local.acr_name != null ? {
      ACR_NAME         = local.acr_name
      ACR_LOGIN_SERVER = "${lower(local.acr_name)}.azurecr.io"
    } : {},
    local.app_name != null ? {
      APP_SERVICE_NAME           = local.app_name
      APP_SERVICE_RESOURCE_GROUP = local.app_rg
    } : {},
    local.aks_name != null ? {
      AKS_CLUSTER_NAME   = local.aks_name
      AKS_RESOURCE_GROUP = local.aks_rg
    } : {},
    var.extra_pipeline_variables,
  )

  pipelines = {
    ci = { name = "${var.pipeline_name_prefix}-ci", yml_path = "pipelines/azure-pipelines-ci.yml" }
    cd = { name = "${var.pipeline_name_prefix}-cd", yml_path = "pipelines/azure-pipelines-cd.yml" }
  }

  # Every pipeline resource is authorized only for these two pipelines (no "allow all pipelines").
  authorizations = merge(
    { for p in keys(local.pipelines) : "endpoint-${p}" => { type = "endpoint", resource_id = azuredevops_serviceendpoint_azurerm.this.id, pipeline = p } },
    { for p in keys(local.pipelines) : "group-${p}" => { type = "variablegroup", resource_id = tostring(azuredevops_variable_group.this.id), pipeline = p } },
    { for e in keys(var.environments) : "env-${e}" => { type = "environment", resource_id = tostring(azuredevops_environment.this[e].id), pipeline = "cd" } },
  )
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-cicd")
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# Azure DevOps project and repository
# ---------------------------------------------------------------------------
resource "azuredevops_project" "this" {
  name               = local.devops_project_name
  description        = "${var.project} (${var.environment}) - managed by Terraform"
  visibility         = "private"
  version_control    = "Git"
  work_item_template = var.work_item_template
  features           = var.project_features
}

resource "azuredevops_git_repository" "this" {
  count = local.use_azure_repos ? 1 : 0

  project_id     = azuredevops_project.this.id
  name           = var.repository_name
  default_branch = local.default_branch_ref

  initialization {
    init_type = "Clean"
  }

  lifecycle {
    # The initial commit is created once; later pushes must not force a new repository.
    ignore_changes = [initialization]
  }
}

resource "azuredevops_serviceendpoint_github" "this" {
  count = local.use_azure_repos ? 0 : 1

  project_id            = azuredevops_project.this.id
  service_endpoint_name = "github-${var.pipeline_name_prefix}"
  description           = "GitHub access for ${var.github_repository} - managed by Terraform"

  auth_personal {
    personal_access_token = var.github_personal_access_token
  }
}

# Pull requests into the default branch need a reviewer and a green CI build (Azure Repos only;
# use GitHub branch protection for GitHub repositories).
resource "azuredevops_branch_policy_min_reviewers" "this" {
  count = local.use_azure_repos ? 1 : 0

  project_id = azuredevops_project.this.id
  enabled    = true
  blocking   = true

  settings {
    reviewer_count                         = var.min_reviewers
    submitter_can_vote                     = var.allow_self_approval
    last_pusher_cannot_approve             = !var.allow_self_approval
    allow_completion_with_rejects_or_waits = false
    on_push_reset_approved_votes           = true

    scope {
      repository_id  = azuredevops_git_repository.this[0].id
      repository_ref = local.default_branch_ref
      match_type     = "Exact"
    }
  }
}

resource "azuredevops_branch_policy_build_validation" "this" {
  count = local.use_azure_repos ? 1 : 0

  project_id = azuredevops_project.this.id
  enabled    = true
  blocking   = true

  settings {
    display_name        = "CI build"
    build_definition_id = azuredevops_build_definition.this["ci"].id
    valid_duration      = 720

    scope {
      repository_id  = azuredevops_git_repository.this[0].id
      repository_ref = local.default_branch_ref
      match_type     = "Exact"
    }
  }
}

# ---------------------------------------------------------------------------
# Azure Resource Manager service connection: workload identity federation with
# a user-assigned managed identity (no client secret, no app registration)
# ---------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "pipeline" {
  name                = "id-${local.name_suffix}-ado"
  resource_group_name = local.resource_group_name
  location            = var.location
  tags                = local.common_tags
}

resource "azuredevops_serviceendpoint_azurerm" "this" {
  project_id                             = azuredevops_project.this.id
  service_endpoint_name                  = var.service_connection_name
  description                            = "Workload identity federation to ${data.azurerm_subscription.current.display_name} - managed by Terraform"
  service_endpoint_authentication_scheme = "WorkloadIdentityFederation"
  azurerm_spn_tenantid                   = data.azurerm_client_config.current.tenant_id
  azurerm_subscription_id                = data.azurerm_subscription.current.subscription_id
  azurerm_subscription_name              = data.azurerm_subscription.current.display_name

  credentials {
    serviceprincipalid = azurerm_user_assigned_identity.pipeline.client_id
  }
}

# Trust tokens that Azure DevOps issues for this service connection only.
resource "azurerm_federated_identity_credential" "pipeline" {
  name                      = "ado-${local.devops_project_name}-${var.service_connection_name}"
  user_assigned_identity_id = azurerm_user_assigned_identity.pipeline.id
  issuer                    = azuredevops_serviceendpoint_azurerm.this.workload_identity_federation_issuer
  subject                   = azuredevops_serviceendpoint_azurerm.this.workload_identity_federation_subject
  audience                  = ["api://AzureADTokenExchange"]
}

resource "azurerm_role_assignment" "pipeline" {
  for_each = local.role_assignments

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.pipeline.principal_id
  principal_type       = "ServicePrincipal"
}

# ---------------------------------------------------------------------------
# Variable group, pipelines, environments
# ---------------------------------------------------------------------------
resource "azuredevops_variable_group" "this" {
  project_id   = azuredevops_project.this.id
  name         = var.variable_group_name
  description  = "Non-secret settings for ${var.pipeline_name_prefix}-ci / -cd - managed by Terraform"
  allow_access = false

  dynamic "variable" {
    for_each = local.pipeline_variables
    content {
      name  = variable.key
      value = variable.value
    }
  }
}

resource "azuredevops_build_definition" "this" {
  for_each = local.pipelines

  project_id = azuredevops_project.this.id
  name       = each.value.name
  path       = "\\${var.pipeline_name_prefix}"

  ci_trigger {
    use_yaml = true
  }

  repository {
    repo_type             = local.use_azure_repos ? "TfsGit" : "GitHub"
    repo_id               = local.use_azure_repos ? azuredevops_git_repository.this[0].id : var.github_repository
    branch_name           = local.default_branch_ref
    yml_path              = each.value.yml_path
    service_connection_id = local.use_azure_repos ? null : azuredevops_serviceendpoint_github.this[0].id
  }
}

resource "azuredevops_environment" "this" {
  for_each = var.environments

  project_id  = azuredevops_project.this.id
  name        = each.key
  description = each.value.description
}

data "azuredevops_group" "project_admins" {
  project_id = azuredevops_project.this.id
  name       = "Project Administrators"
}

resource "azuredevops_check_approval" "this" {
  for_each = { for k, v in var.environments : k => v if v.require_approval }

  project_id                 = azuredevops_project.this.id
  target_resource_id         = azuredevops_environment.this[each.key].id
  target_resource_type       = "environment"
  approvers                  = length(var.approver_ids) > 0 ? var.approver_ids : [data.azuredevops_group.project_admins.origin_id]
  minimum_required_approvers = 1
  requester_can_approve      = var.allow_self_approval
  instructions               = "Check the ${each.key} plan and the CI run before approving."
  timeout                    = var.approval_timeout_minutes
}

# Only runs from the default branch may deploy to environments that need approval.
resource "azuredevops_check_branch_control" "this" {
  for_each = { for k, v in var.environments : k => v if v.require_approval }

  project_id           = azuredevops_project.this.id
  display_name         = "Only ${var.default_branch}"
  target_resource_id   = azuredevops_environment.this[each.key].id
  target_resource_type = "environment"
  allowed_branches     = local.default_branch_ref
}

resource "azuredevops_pipeline_authorization" "this" {
  for_each = local.authorizations

  project_id  = azuredevops_project.this.id
  resource_id = each.value.resource_id
  type        = each.value.type
  pipeline_id = azuredevops_build_definition.this[each.value.pipeline].id
}
