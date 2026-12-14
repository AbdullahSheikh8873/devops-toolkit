locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  create_private_zone = var.private_zone_name != null
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-dns")
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# Public zone
# ---------------------------------------------------------------------------
resource "azurerm_dns_zone" "public" {
  name                = var.zone_name
  resource_group_name = local.resource_group_name
  tags                = local.common_tags
}

# Public record sets still take zone_name + resource_group_name in azurerm 5.x
# (only the private DNS resources moved to private_dns_zone_id).
resource "azurerm_dns_a_record" "this" {
  for_each = var.a_records

  name                = each.key
  zone_name           = azurerm_dns_zone.public.name
  resource_group_name = local.resource_group_name
  ttl                 = each.value.ttl
  records             = each.value.target_resource_id == null ? each.value.records : null
  target_resource_id  = each.value.target_resource_id
  tags                = local.common_tags
}

resource "azurerm_dns_cname_record" "this" {
  for_each = var.cname_records

  name                = each.key
  zone_name           = azurerm_dns_zone.public.name
  resource_group_name = local.resource_group_name
  ttl                 = each.value.ttl
  record              = each.value.record
  tags                = local.common_tags
}

resource "azurerm_dns_txt_record" "this" {
  for_each = var.txt_records

  name                = each.key
  zone_name           = azurerm_dns_zone.public.name
  resource_group_name = local.resource_group_name
  ttl                 = each.value.ttl
  tags                = local.common_tags

  dynamic "record" {
    for_each = toset(each.value.values)

    content {
      value = record.value
    }
  }
}

# ---------------------------------------------------------------------------
# Optional private zone (resolves only inside linked VNets)
# ---------------------------------------------------------------------------
resource "azurerm_private_dns_zone" "this" {
  count = local.create_private_zone ? 1 : 0

  name                = var.private_zone_name
  resource_group_name = local.resource_group_name
  tags                = local.common_tags
}

# azurerm 5.x: the link takes private_dns_zone_id (private_dns_zone_name / resource_group_name were removed).
resource "azurerm_private_dns_zone_virtual_network_link" "this" {
  for_each = local.create_private_zone ? var.private_zone_vnet_links : {}

  name                 = "vnetlink-${each.key}"
  private_dns_zone_id  = azurerm_private_dns_zone.this[0].id
  virtual_network_id   = each.value.virtual_network_id
  registration_enabled = each.value.registration_enabled
  tags                 = local.common_tags
}

resource "azurerm_private_dns_a_record" "this" {
  for_each = local.create_private_zone ? var.private_a_records : {}

  name                = each.key
  private_dns_zone_id = azurerm_private_dns_zone.this[0].id
  ttl                 = each.value.ttl
  records             = each.value.records
  tags                = local.common_tags
}

resource "azurerm_private_dns_cname_record" "this" {
  for_each = local.create_private_zone ? var.private_cname_records : {}

  name                = each.key
  private_dns_zone_id = azurerm_private_dns_zone.this[0].id
  ttl                 = each.value.ttl
  record              = each.value.record
  tags                = local.common_tags
}
