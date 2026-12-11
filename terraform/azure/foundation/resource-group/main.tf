locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })
}

resource "azurerm_resource_group" "this" {
  for_each = var.resource_groups

  name     = coalesce(each.value.name, "rg-${var.project}-${var.environment}-${each.key}")
  location = coalesce(each.value.location, var.location)
  tags     = merge(local.common_tags, each.value.tags)
}

# A CanNotDelete lock still allows changes, but blocks deleting the group or anything in it.
resource "azurerm_management_lock" "this" {
  for_each = { for k, v in var.resource_groups : k => v if v.lock }

  name       = "lock-${azurerm_resource_group.this[each.key].name}"
  scope      = azurerm_resource_group.this[each.key].id
  lock_level = "CanNotDelete"
  notes      = "Managed by Terraform (foundation/resource-group). Set lock = false and apply before deleting."
}
