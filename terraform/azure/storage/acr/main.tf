locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  # "cr" + project+environment (letters and digits only) + 4 random chars; registry names are global.
  registry_name = coalesce(
    var.registry_name,
    "cr${substr(replace(local.name_suffix, "-", ""), 0, 40)}${random_string.suffix.result}"
  )

  is_premium = var.sku == "Premium"

  role_assignments = merge(
    { for id in var.acr_pull_principal_ids : "pull-${id}" => { principal_id = id, role = "AcrPull" } },
    { for id in var.acr_push_principal_ids : "push-${id}" => { principal_id = id, role = "AcrPush" } },
  )
}

resource "random_string" "suffix" {
  length  = 4
  lower   = true
  upper   = false
  numeric = true
  special = false
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-acr")
  location = var.location
  tags     = local.common_tags
}

# The encryption block is for customer-managed keys only (empty by default in azurerm 5.x);
# images are always encrypted at rest with platform-managed keys.
resource "azurerm_container_registry" "this" {
  #checkov:skip=CKV_AZURE_139:Basic and Standard registries cannot disable the public endpoint (Premium + private endpoint only); access needs Entra ID / RBAC.
  #checkov:skip=CKV_AZURE_163:Image vulnerability scanning is Microsoft Defender for Containers, a subscription-level paid plan.
  #checkov:skip=CKV_AZURE_164:Content trust needs the Premium SKU; sign images with Notation and verify them at deploy time instead.
  #checkov:skip=CKV_AZURE_165:Geo-replication needs Premium (~$50/month per replica); it is a variable (georeplication_locations).
  #checkov:skip=CKV_AZURE_166:Quarantine is a Premium preview feature that blocks pulls until a scanner releases the image.
  #checkov:skip=CKV_AZURE_233:Zone redundancy needs Premium; it is a variable (zone_redundancy_enabled).
  name                          = local.registry_name
  resource_group_name           = local.resource_group_name
  location                      = var.location
  sku                           = var.sku
  admin_enabled                 = false
  anonymous_pull_enabled        = false
  public_network_access_enabled = true
  # Premium-only settings: null keeps them unset on Basic / Standard.
  zone_redundancy_enabled  = local.is_premium ? var.zone_redundancy_enabled : null
  retention_policy_in_days = local.is_premium ? var.retention_policy_in_days : null
  data_endpoint_enabled    = local.is_premium ? true : null
  tags                     = local.common_tags

  dynamic "georeplications" {
    for_each = local.is_premium ? toset(var.georeplication_locations) : []

    content {
      location                = georeplications.value
      zone_redundancy_enabled = var.zone_redundancy_enabled
      # Required in every georeplications block in azurerm 5.x.
      global_endpoint_routing_enabled = var.global_endpoint_routing_enabled
      tags                            = local.common_tags
    }
  }
}

# Least privilege: AcrPull for runtimes (AKS kubelet, App Service, Container Apps), AcrPush for CI.
resource "azurerm_role_assignment" "this" {
  for_each = local.role_assignments

  scope                = azurerm_container_registry.this.id
  role_definition_name = each.value.role
  principal_id         = each.value.principal_id
}
