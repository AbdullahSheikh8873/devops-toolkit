locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  # Developer SKU is a shared, free service: no public IP and no AzureBastionSubnet.
  is_developer = var.sku == "Developer"
  is_standard  = var.sku == "Standard" || var.sku == "Premium"
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-bastion")
  location = var.location
  tags     = local.common_tags
}

resource "azurerm_public_ip" "bastion" {
  count = local.is_developer ? 0 : 1

  name                = "pip-${local.name_suffix}-bas"
  resource_group_name = local.resource_group_name
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = var.zones
  tags                = local.common_tags
}

resource "azurerm_bastion_host" "this" {
  name                = "bas-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  sku                 = var.sku
  zones               = local.is_developer ? null : var.zones
  virtual_network_id  = local.is_developer ? var.virtual_network_id : null
  copy_paste_enabled  = var.copy_paste_enabled
  # Standard/Premium-only features; null keeps them unset on the cheaper SKUs.
  scale_units            = local.is_standard ? var.scale_units : null
  tunneling_enabled      = local.is_standard ? var.tunneling_enabled : null
  file_copy_enabled      = local.is_standard ? var.file_copy_enabled : null
  ip_connect_enabled     = local.is_standard ? var.ip_connect_enabled : null
  shareable_link_enabled = local.is_standard ? false : null
  tags                   = local.common_tags

  dynamic "ip_configuration" {
    for_each = local.is_developer ? [] : [1]

    content {
      name                 = "ipconfig"
      subnet_id            = var.subnet_id
      public_ip_address_id = azurerm_public_ip.bastion[0].id
    }
  }
}
