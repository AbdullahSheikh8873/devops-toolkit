locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  # No frontend subnet = public load balancer (lbe-), otherwise internal (lbi-).
  is_public     = var.frontend_subnet_id == null
  lb_name       = "${local.is_public ? "lbe" : "lbi"}-${local.name_suffix}"
  frontend_name = "fe-${local.is_public ? "public" : "private"}"

  # Outbound rules only exist on public load balancers.
  outbound_rule_enabled = local.is_public && var.enable_outbound_rule
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-lb")
  location = var.location
  tags     = local.common_tags
}

resource "azurerm_public_ip" "lb" {
  count = local.is_public ? 1 : 0

  name                = "pip-${local.name_suffix}-lb"
  resource_group_name = local.resource_group_name
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = var.zones
  domain_name_label   = var.domain_name_label
  tags                = local.common_tags
}

resource "azurerm_lb" "this" {
  name                = local.lb_name
  resource_group_name = local.resource_group_name
  location            = var.location
  sku                 = "Standard"
  tags                = local.common_tags

  frontend_ip_configuration {
    name                          = local.frontend_name
    public_ip_address_id          = local.is_public ? azurerm_public_ip.lb[0].id : null
    subnet_id                     = var.frontend_subnet_id
    private_ip_address_allocation = local.is_public ? null : (var.frontend_private_ip_address == null ? "Dynamic" : "Static")
    private_ip_address            = local.is_public ? null : var.frontend_private_ip_address
    zones                         = local.is_public ? null : var.zones
  }
}

resource "azurerm_lb_backend_address_pool" "this" {
  name            = "bepool-${var.backend_pool_name}"
  loadbalancer_id = azurerm_lb.this.id
}

resource "azurerm_lb_probe" "this" {
  name                = "probe-${lower(var.health_probe.protocol)}-${var.health_probe.port}"
  loadbalancer_id     = azurerm_lb.this.id
  protocol            = var.health_probe.protocol
  port                = var.health_probe.port
  request_path        = var.health_probe.protocol == "Tcp" ? null : var.health_probe.request_path
  interval_in_seconds = var.health_probe.interval_in_seconds
  probe_threshold     = var.health_probe.probe_threshold
}

resource "azurerm_lb_rule" "this" {
  for_each = var.lb_rules

  name                           = "rule-${each.key}"
  loadbalancer_id                = azurerm_lb.this.id
  frontend_ip_configuration_name = local.frontend_name
  protocol                       = each.value.protocol
  frontend_port                  = each.value.frontend_port
  backend_port                   = each.value.backend_port
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.this.id]
  probe_id                       = azurerm_lb_probe.this.id
  idle_timeout_in_minutes        = each.value.idle_timeout_in_minutes
  load_distribution              = each.value.load_distribution
  # azurerm 5.x names (enable_floating_ip / enable_tcp_reset were removed).
  floating_ip_enabled = false
  tcp_reset_enabled   = true
  # With an explicit outbound rule, inbound rules must not also hand out SNAT ports.
  disable_outbound_snat = local.outbound_rule_enabled
}

# Backends in private subnets (foundation/vnet default) have no other way out to the internet.
resource "azurerm_lb_outbound_rule" "this" {
  count = local.outbound_rule_enabled ? 1 : 0

  name                     = "outbound-all"
  loadbalancer_id          = azurerm_lb.this.id
  protocol                 = "All"
  backend_address_pool_id  = azurerm_lb_backend_address_pool.this.id
  allocated_outbound_ports = var.outbound_allocated_ports
  idle_timeout_in_minutes  = 4
  tcp_reset_enabled        = true

  frontend_ip_configuration {
    name = local.frontend_name
  }
}

# Inbound NAT rule V2: frontend ports ssh_nat_frontend_port_start.. map to port 22 of each pool member.
resource "azurerm_lb_nat_rule" "ssh" {
  count = var.enable_ssh_nat_rule ? 1 : 0

  name                           = "nat-ssh"
  resource_group_name            = local.resource_group_name
  loadbalancer_id                = azurerm_lb.this.id
  frontend_ip_configuration_name = local.frontend_name
  protocol                       = "Tcp"
  frontend_port_start            = var.ssh_nat_frontend_port_start
  frontend_port_end              = var.ssh_nat_frontend_port_start + var.ssh_nat_max_backends - 1
  backend_port                   = 22
  backend_address_pool_id        = azurerm_lb_backend_address_pool.this.id
  idle_timeout_in_minutes        = 4
  floating_ip_enabled            = false
  tcp_reset_enabled              = true
}

# Optional: put existing VM NICs into the pool (VMSS joins through its own load_balancer_backend_address_pool_ids input).
resource "azurerm_network_interface_backend_address_pool_association" "this" {
  for_each = var.backend_nic_ip_configurations

  network_interface_id    = each.value.network_interface_id
  ip_configuration_name   = each.value.ip_configuration_name
  backend_address_pool_id = azurerm_lb_backend_address_pool.this.id
}
