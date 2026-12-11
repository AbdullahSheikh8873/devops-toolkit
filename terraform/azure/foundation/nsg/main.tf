locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  # Built-in rules, switched on per NSG.
  builtin_rules = {
    AllowHttpHttpsInbound = {
      flag                       = "allow_http_https_inbound"
      priority                   = 100
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_address_prefixes    = ["Internet"]
      source_port_range          = "*"
      destination_address_prefix = "*"
      destination_port_ranges    = ["80", "443"]
      description                = "HTTP/HTTPS from the internet (public web tier only)."
    }
    AllowSshInbound = {
      flag                       = "allow_ssh_inbound"
      priority                   = 110
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_address_prefixes    = var.ssh_allowed_cidrs
      source_port_range          = "*"
      destination_address_prefix = "*"
      destination_port_ranges    = ["22"]
      description                = "SSH from ssh_allowed_cidrs only."
    }
    AllowVnetInbound = {
      flag                       = "allow_vnet_inbound"
      priority                   = 120
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "*"
      source_address_prefixes    = ["VirtualNetwork"]
      source_port_range          = "*"
      destination_address_prefix = "VirtualNetwork"
      destination_port_ranges    = ["*"]
      description                = "Any traffic from inside the VNet (and peered VNets)."
    }
    AllowAzureLoadBalancerInbound = {
      flag                       = "deny_all_inbound"
      priority                   = 4095
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "*"
      source_address_prefixes    = ["AzureLoadBalancer"]
      source_port_range          = "*"
      destination_address_prefix = "*"
      destination_port_ranges    = ["*"]
      description                = "Load balancer health probes (needed once DenyAllInbound overrides the default rules)."
    }
    DenyAllInbound = {
      flag                       = "deny_all_inbound"
      priority                   = 4096
      direction                  = "Inbound"
      access                     = "Deny"
      protocol                   = "*"
      source_address_prefixes    = ["*"]
      source_port_range          = "*"
      destination_address_prefix = "*"
      destination_port_ranges    = ["*"]
      description                = "Explicit deny: overrides Azure's default AllowVnetInBound, so only the rules above apply."
    }
  }

  # Built-in + custom rules of every NSG, normalised to one object shape: "<nsg>.<rule name>" => rule.
  all_rules = flatten([
    for nsg_key, nsg in var.network_security_groups : concat(
      [for rule_name, r in local.builtin_rules : merge(r, { nsg = nsg_key, name = rule_name }) if nsg[r.flag]],
      [for rule_name, r in nsg.rules : merge(r, { nsg = nsg_key, name = rule_name, flag = null })]
    )
  ])

  rules = {
    for r in local.all_rules : "${r.nsg}.${r.name}" => {
      nsg                        = r.nsg
      name                       = r.name
      priority                   = r.priority
      direction                  = r.direction
      access                     = r.access
      protocol                   = r.protocol
      source_address_prefixes    = tolist(r.source_address_prefixes)
      source_port_range          = r.source_port_range
      destination_address_prefix = r.destination_address_prefix
      destination_port_ranges    = tolist(r.destination_port_ranges)
      description                = r.description
    }
  }

  associations = merge([
    for nsg_key, nsg in var.network_security_groups : {
      for label, subnet_id in nsg.subnet_ids : "${nsg_key}.${label}" => { nsg = nsg_key, subnet_id = subnet_id }
    }
  ]...)
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-nsg")
  location = var.location
  tags     = local.common_tags
}

resource "azurerm_network_security_group" "this" {
  for_each = var.network_security_groups

  name                = "nsg-${local.name_suffix}-${each.key}"
  resource_group_name = local.resource_group_name
  location            = var.location
  tags                = local.common_tags
}

# Separate rule resources (not inline security_rule blocks), so rules can be changed one by one.
resource "azurerm_network_security_rule" "this" {
  #checkov:skip=CKV_AZURE_160:Port 80 from the internet is only opened by allow_http_https_inbound for a public web tier (HTTP -> HTTPS redirect).
  for_each = local.rules

  name                        = each.value.name
  resource_group_name         = local.resource_group_name
  network_security_group_name = azurerm_network_security_group.this[each.value.nsg].name
  priority                    = each.value.priority
  direction                   = each.value.direction
  access                      = each.value.access
  protocol                    = each.value.protocol
  description                 = each.value.description

  source_port_range = each.value.source_port_range

  # Azure rejects the plural form with a single "*" / service tag, so use the singular one there.
  source_address_prefix   = length(each.value.source_address_prefixes) == 1 ? each.value.source_address_prefixes[0] : null
  source_address_prefixes = length(each.value.source_address_prefixes) > 1 ? each.value.source_address_prefixes : null

  destination_address_prefix = each.value.destination_address_prefix

  destination_port_range  = length(each.value.destination_port_ranges) == 1 ? each.value.destination_port_ranges[0] : null
  destination_port_ranges = length(each.value.destination_port_ranges) > 1 ? each.value.destination_port_ranges : null
}

resource "azurerm_subnet_network_security_group_association" "this" {
  for_each = local.associations

  subnet_id                 = each.value.subnet_id
  network_security_group_id = azurerm_network_security_group.this[each.value.nsg].id
}
