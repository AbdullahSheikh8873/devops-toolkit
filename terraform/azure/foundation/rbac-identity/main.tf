data "azurerm_client_config" "current" {}

locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name
  resource_group_id   = "/subscriptions/${data.azurerm_client_config.current.subscription_id}/resourceGroups/${local.resource_group_name}"

  # Stable keys: removing one assignment does not recreate the others.
  role_assignments = {
    for ra in var.role_assignments :
    "${lower(ra.scope)}|${ra.role_definition_name}|${coalesce(ra.principal_id, "identity")}" => ra
  }
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${var.project}-${var.environment}-identity")
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# User-assigned managed identity
# ---------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "this" {
  name                = "id-${var.project}-${var.environment}-${var.identity_name}"
  resource_group_name = local.resource_group_name
  location            = var.location
  tags                = local.common_tags
}

resource "azurerm_role_assignment" "this" {
  for_each = local.role_assignments

  scope                = each.value.scope
  role_definition_name = each.value.role_definition_name
  principal_id         = coalesce(each.value.principal_id, azurerm_user_assigned_identity.this.principal_id)
  # A brand-new managed identity may not have replicated in Entra ID yet; the type skips that lookup.
  principal_type = each.value.principal_id == null ? "ServicePrincipal" : each.value.principal_type
  description    = each.value.description
}

resource "azurerm_federated_identity_credential" "this" {
  for_each = merge(var.identity_federated_credentials, var.add_github_subjects_to_identity ? local.github_subjects_for_identity : {})

  name = each.key
  # azurerm 5.x: the parent identity is user_assigned_identity_id (parent_id was removed).
  user_assigned_identity_id = azurerm_user_assigned_identity.this.id
  issuer                    = each.value.issuer
  subject                   = each.value.subject
  audience                  = each.value.audience
}

# ---------------------------------------------------------------------------
# Custom role definition example: operate (not create or delete) VMs in one resource group
# ---------------------------------------------------------------------------
resource "azurerm_role_definition" "vm_operator" {
  count = var.create_custom_role ? 1 : 0

  name        = "VM Operator (${var.project}-${var.environment})"
  description = "Read, start, restart, stop and deallocate virtual machines in ${local.resource_group_name}. Managed by Terraform."
  scope       = local.resource_group_id

  permissions {
    actions     = var.custom_role_actions
    not_actions = []
  }

  assignable_scopes = [local.resource_group_id]

  depends_on = [azurerm_resource_group.this]
}

resource "azurerm_role_assignment" "vm_operator" {
  count = var.create_custom_role ? 1 : 0

  scope              = local.resource_group_id
  role_definition_id = azurerm_role_definition.vm_operator[0].role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.this.principal_id
  principal_type     = "ServicePrincipal"
}
