locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  https_enabled = var.https_certificate_key_vault_secret_id != null
  sku_name      = var.enable_waf ? "WAF_v2" : "Standard_v2"

  # Child names (the gateway refers to its own blocks by name).
  frontend_ip_name      = "feip-public"
  frontend_port_http    = "port-80"
  frontend_port_https   = "port-443"
  backend_pool_name     = "bepool-${var.backend_name}"
  backend_settings_name = "be-settings-${var.backend_name}"
  probe_name            = "probe-${var.backend_name}"
  listener_http         = "listener-http"
  listener_https        = "listener-https"
  ssl_certificate_name  = "cert-kv"
  redirect_name         = "redirect-http-to-https"
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-agw")
  location = var.location
  tags     = local.common_tags
}

resource "azurerm_public_ip" "agw" {
  name                = "pip-${local.name_suffix}-agw"
  resource_group_name = local.resource_group_name
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = var.zones
  domain_name_label   = var.domain_name_label
  tags                = local.common_tags
}

# ---------------------------------------------------------------------------
# Key Vault certificate access (HTTPS listener only)
# ---------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "agw" {
  count = local.https_enabled ? 1 : 0

  name                = "id-${local.name_suffix}-agw"
  resource_group_name = local.resource_group_name
  location            = var.location
  tags                = local.common_tags
}

# The gateway reads the certificate (stored as a Key Vault secret) with this identity.
resource "azurerm_role_assignment" "agw_kv_secrets" {
  count = local.https_enabled && var.key_vault_id != null ? 1 : 0

  scope                = var.key_vault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.agw[0].principal_id
  principal_type       = "ServicePrincipal"
}

# ---------------------------------------------------------------------------
# WAF policy (WAF_v2 only)
# ---------------------------------------------------------------------------
resource "azurerm_web_application_firewall_policy" "this" {
  count = var.enable_waf ? 1 : 0

  name                = "waf-${local.name_suffix}-agw"
  resource_group_name = local.resource_group_name
  location            = var.location
  tags                = local.common_tags

  policy_settings {
    enabled                     = true
    mode                        = var.waf_mode
    request_body_check          = true
    max_request_body_size_in_kb = 128
    file_upload_limit_in_mb     = 100
  }

  managed_rules {
    managed_rule_set {
      type    = "Microsoft_DefaultRuleSet"
      version = "2.1"
    }

    managed_rule_set {
      type    = "Microsoft_BotManagerRuleSet"
      version = "1.1"
    }
  }
}

# ---------------------------------------------------------------------------
# Application Gateway v2
# ---------------------------------------------------------------------------
resource "azurerm_application_gateway" "this" {
  #checkov:skip=CKV_AZURE_217:Port 80 only issues a 301 to HTTPS once https_certificate_key_vault_secret_id is set; HTTP-only is the no-certificate practice default.
  name                = "agw-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  zones               = var.zones
  # azurerm 5.x name (enable_http2 was removed).
  http2_enabled                     = true
  firewall_policy_id                = var.enable_waf ? azurerm_web_application_firewall_policy.this[0].id : null
  force_firewall_policy_association = var.enable_waf
  tags                              = local.common_tags

  sku {
    name = local.sku_name
    tier = local.sku_name
  }

  autoscale_configuration {
    min_capacity = var.autoscale_min_capacity
    max_capacity = var.autoscale_max_capacity
  }

  gateway_ip_configuration {
    name      = "gwip"
    subnet_id = var.subnet_id
  }

  frontend_ip_configuration {
    name                 = local.frontend_ip_name
    public_ip_address_id = azurerm_public_ip.agw.id
  }

  frontend_port {
    name = local.frontend_port_http
    port = 80
  }

  dynamic "frontend_port" {
    for_each = local.https_enabled ? [1] : []

    content {
      name = local.frontend_port_https
      port = 443
    }
  }

  dynamic "identity" {
    for_each = local.https_enabled ? [1] : []

    content {
      type         = "UserAssigned"
      identity_ids = [azurerm_user_assigned_identity.agw[0].id]
    }
  }

  dynamic "ssl_certificate" {
    for_each = local.https_enabled ? [1] : []

    content {
      name                = local.ssl_certificate_name
      key_vault_secret_id = var.https_certificate_key_vault_secret_id
    }
  }

  # TLS 1.2+ with strong (ECDHE + GCM) ciphers only; the "S" variant drops the CBC suites.
  ssl_policy {
    policy_type = "Predefined"
    policy_name = "AppGwSslPolicy20220101S"
  }

  backend_address_pool {
    name         = local.backend_pool_name
    fqdns        = var.backend_fqdns
    ip_addresses = var.backend_ip_addresses
  }

  backend_http_settings {
    name                                = local.backend_settings_name
    protocol                            = var.backend_protocol
    port                                = var.backend_port
    cookie_based_affinity               = "Disabled"
    request_timeout                     = var.backend_request_timeout
    probe_name                          = local.probe_name
    pick_host_name_from_backend_address = var.pick_host_name_from_backend_address
  }

  probe {
    name                                      = local.probe_name
    protocol                                  = var.backend_protocol
    path                                      = var.health_probe_path
    interval                                  = 30
    timeout                                   = 30
    unhealthy_threshold                       = 3
    pick_host_name_from_backend_http_settings = var.pick_host_name_from_backend_address
    host                                      = var.pick_host_name_from_backend_address ? null : "127.0.0.1"

    match {
      status_code = ["200-399"]
    }
  }

  http_listener {
    name                           = local.listener_http
    frontend_ip_configuration_name = local.frontend_ip_name
    frontend_port_name             = local.frontend_port_http
    protocol                       = "Http"
    host_names                     = length(var.listener_host_names) > 0 ? var.listener_host_names : null
  }

  dynamic "http_listener" {
    for_each = local.https_enabled ? [1] : []

    content {
      name                           = local.listener_https
      frontend_ip_configuration_name = local.frontend_ip_name
      frontend_port_name             = local.frontend_port_https
      protocol                       = "Https"
      ssl_certificate_name           = local.ssl_certificate_name
      host_names                     = length(var.listener_host_names) > 0 ? var.listener_host_names : null
    }
  }

  # With HTTPS, port 80 only redirects (301) to 443.
  dynamic "redirect_configuration" {
    for_each = local.https_enabled ? [1] : []

    content {
      name                 = local.redirect_name
      redirect_type        = "Permanent"
      target_listener_name = local.listener_https
      include_path         = true
      include_query_string = true
    }
  }

  request_routing_rule {
    name                        = "rule-http"
    priority                    = 100
    rule_type                   = "Basic"
    http_listener_name          = local.listener_http
    backend_address_pool_name   = local.https_enabled ? null : local.backend_pool_name
    backend_http_settings_name  = local.https_enabled ? null : local.backend_settings_name
    redirect_configuration_name = local.https_enabled ? local.redirect_name : null
  }

  dynamic "request_routing_rule" {
    for_each = local.https_enabled ? [1] : []

    content {
      name                       = "rule-https"
      priority                   = 110
      rule_type                  = "Basic"
      http_listener_name         = local.listener_https
      backend_address_pool_name  = local.backend_pool_name
      backend_http_settings_name = local.backend_settings_name
    }
  }

  # The identity must be able to read the certificate before the gateway is created.
  depends_on = [azurerm_role_assignment.agw_kv_secrets]
}
