# GitHub Actions OIDC: workflows exchange their GitHub-issued token for an Entra ID token,
# so no client secret is ever stored in GitHub. Use azure/login with client-id, tenant-id
# and subscription-id (all non-secret).

data "azuread_client_config" "current" {}

locals {
  github_issuer   = "https://token.actions.githubusercontent.com"
  github_audience = ["api://AzureADTokenExchange"]
  github_repo     = "${coalesce(var.github_org, "unset")}/${coalesce(var.github_repo, "unset")}"

  # Credential name => token subject. Names allow letters, digits, - and _ only.
  github_subjects = merge(
    { for b in var.github_branches : "github-branch-${replace(b, "/[^a-zA-Z0-9_-]/", "-")}" => "repo:${local.github_repo}:ref:refs/heads/${b}" },
    { for e in var.github_environments : "github-env-${replace(e, "/[^a-zA-Z0-9_-]/", "-")}" => "repo:${local.github_repo}:environment:${e}" },
    var.github_allow_pull_requests ? { "github-pull-request" = "repo:${local.github_repo}:pull_request" } : {}
  )

  github_subjects_for_identity = {
    for name, subject in local.github_subjects : name => {
      issuer   = local.github_issuer
      subject  = subject
      audience = local.github_audience
    }
  }

  github_role_assignments = var.enable_github_oidc ? {
    for ra in var.github_role_assignments : "${lower(ra.scope)}|${ra.role_definition_name}" => ra
  } : {}
}

resource "azuread_application" "github" {
  count = var.enable_github_oidc ? 1 : 0

  display_name     = "${var.project}-${var.environment}-github-actions"
  description      = "GitHub Actions OIDC sign-in for ${local.github_repo}. Managed by Terraform."
  owners           = [data.azuread_client_config.current.object_id]
  sign_in_audience = "AzureADMyOrg"
  notes            = "Owner: ${var.owner}. No client secrets: federated credentials only."
}

resource "azuread_service_principal" "github" {
  count = var.enable_github_oidc ? 1 : 0

  client_id = azuread_application.github[0].client_id
  owners    = [data.azuread_client_config.current.object_id]
}

resource "azuread_application_federated_identity_credential" "github" {
  #checkov:skip=CKV_AZURE_249:Subjects are built from github_org/github_repo and pinned to exact branches, environments or pull_request; no wildcards are possible.
  for_each = var.enable_github_oidc ? local.github_subjects : {}

  application_id = azuread_application.github[0].id
  display_name   = each.key
  description    = "GitHub Actions: ${each.value}"
  issuer         = local.github_issuer
  subject        = each.value
  audiences      = local.github_audience
}

resource "azurerm_role_assignment" "github" {
  for_each = local.github_role_assignments

  scope                = each.value.scope
  role_definition_name = each.value.role_definition_name
  principal_id         = azuread_service_principal.github[0].object_id
  principal_type       = "ServicePrincipal"
}
