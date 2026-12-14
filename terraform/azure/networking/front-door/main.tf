locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  is_premium        = var.sku_name == "Premium_AzureFrontDoor"
  custom_domain     = var.custom_domain_host_name != null
  manage_dns        = local.custom_domain && var.dns_zone_id != null
  origin_host_hdr   = coalesce(var.origin_host_header, var.origin_host_name)
  origin_group_name = "og-${var.origin_name}"

  # /subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/dnsZones/<zone>
  dns_zone_parts = local.manage_dns ? split("/", var.dns_zone_id) : []
  dns_zone_rg    = local.manage_dns ? local.dns_zone_parts[4] : null
  dns_zone_name  = local.manage_dns ? local.dns_zone_parts[8] : null
  dns_record     = local.manage_dns ? trimsuffix(var.custom_domain_host_name, ".${local.dns_zone_name}") : null

  # Front Door WAF policy names allow letters and digits only.
  waf_policy_name = "waf${replace(local.name_suffix, "-", "")}afd"
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-afd")
  location = var.location
  tags     = local.common_tags
}

resource "azurerm_cdn_frontdoor_profile" "this" {
  name                     = "afd-${local.name_suffix}"
  resource_group_name      = local.resource_group_name
  sku_name                 = var.sku_name
  response_timeout_seconds = var.response_timeout_seconds
  tags                     = local.common_tags
}

# Host name: <name>-<hash>.<z01>.azurefd.net (the hash makes it globally unique).
resource "azurerm_cdn_frontdoor_endpoint" "this" {
  name                     = "fde-${local.name_suffix}"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this.id
  enabled                  = true
  tags                     = local.common_tags
}

resource "azurerm_cdn_frontdoor_origin_group" "this" {
  name                                                      = local.origin_group_name
  cdn_frontdoor_profile_id                                  = azurerm_cdn_frontdoor_profile.this.id
  session_affinity_enabled                                  = false
  restore_traffic_time_to_healed_or_new_endpoint_in_minutes = 10

  health_probe {
    protocol            = "Https"
    request_type        = "HEAD"
    path                = var.health_probe_path
    interval_in_seconds = var.health_probe_interval_in_seconds
  }

  load_balancing {
    sample_size                        = 4
    successful_samples_required        = 3
    additional_latency_in_milliseconds = 50
  }
}

resource "azurerm_cdn_frontdoor_origin" "this" {
  name                          = "origin-${var.origin_name}"
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.this.id
  enabled                       = true
  host_name                     = var.origin_host_name
  origin_host_header            = local.origin_host_hdr
  http_port                     = 80
  https_port                    = 443
  priority                      = 1
  weight                        = 1000
  # Front Door validates the origin's TLS certificate against origin_host_header.
  certificate_name_check_enabled = true
}

# ---------------------------------------------------------------------------
# Optional custom domain (Front Door managed certificate)
# ---------------------------------------------------------------------------
resource "azurerm_cdn_frontdoor_custom_domain" "this" {
  count = local.custom_domain ? 1 : 0

  name                     = "cd-${replace(var.custom_domain_host_name, ".", "-")}"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this.id
  host_name                = var.custom_domain_host_name
  dns_zone_id              = var.dns_zone_id

  tls {
    certificate_type = "ManagedCertificate"
    # azurerm 5.x name (tls.minimum_tls_version was removed).
    minimum_version = "TLS12"
  }
}

# Domain ownership proof: _dnsauth.<record> TXT = validation token.
resource "azurerm_dns_txt_record" "validation" {
  count = local.manage_dns ? 1 : 0

  name                = "_dnsauth.${local.dns_record}"
  zone_name           = local.dns_zone_name
  resource_group_name = local.dns_zone_rg
  ttl                 = 3600
  tags                = local.common_tags

  record {
    value = azurerm_cdn_frontdoor_custom_domain.this[0].validation_token
  }
}

resource "azurerm_dns_cname_record" "custom_domain" {
  count = local.manage_dns ? 1 : 0

  name                = local.dns_record
  zone_name           = local.dns_zone_name
  resource_group_name = local.dns_zone_rg
  ttl                 = 3600
  record              = azurerm_cdn_frontdoor_endpoint.this.host_name
  tags                = local.common_tags

  depends_on = [azurerm_cdn_frontdoor_route.this, azurerm_cdn_frontdoor_security_policy.this]
}

# ---------------------------------------------------------------------------
# Route
# ---------------------------------------------------------------------------
resource "azurerm_cdn_frontdoor_route" "this" {
  name                            = "route-default"
  cdn_frontdoor_endpoint_id       = azurerm_cdn_frontdoor_endpoint.this.id
  cdn_frontdoor_origin_group_id   = azurerm_cdn_frontdoor_origin_group.this.id
  cdn_frontdoor_origin_ids        = [azurerm_cdn_frontdoor_origin.this.id]
  cdn_frontdoor_custom_domain_ids = local.custom_domain ? [azurerm_cdn_frontdoor_custom_domain.this[0].id] : []
  enabled                         = true
  patterns_to_match               = ["/*"]
  supported_protocols             = ["Http", "Https"]
  https_redirect_enabled          = true
  forwarding_protocol             = "HttpsOnly"
  link_to_default_domain          = true

  dynamic "cache" {
    for_each = var.enable_caching ? [1] : []

    content {
      query_string_caching_behavior = "IgnoreQueryString"
      compression_enabled           = true
      content_types_to_compress     = ["text/html", "text/css", "application/javascript", "application/json", "image/svg+xml"]
    }
  }
}

resource "azurerm_cdn_frontdoor_custom_domain_association" "this" {
  count = local.custom_domain ? 1 : 0

  cdn_frontdoor_custom_domain_id = azurerm_cdn_frontdoor_custom_domain.this[0].id
  cdn_frontdoor_route_ids        = [azurerm_cdn_frontdoor_route.this.id]
}

# ---------------------------------------------------------------------------
# Optional WAF (managed rule sets need Premium; Standard gets custom rules only)
# ---------------------------------------------------------------------------
resource "azurerm_cdn_frontdoor_firewall_policy" "this" {
  count = var.enable_waf ? 1 : 0

  name                              = local.waf_policy_name
  resource_group_name               = local.resource_group_name
  sku_name                          = var.sku_name
  enabled                           = true
  mode                              = var.waf_mode
  request_body_check_enabled        = true
  custom_block_response_status_code = 403
  tags                              = local.common_tags

  # Works on Standard and Premium: throttle a single client IP.
  custom_rule {
    name                           = "RateLimitPerIp"
    enabled                        = true
    priority                       = 100
    type                           = "RateLimitRule"
    action                         = "Block"
    rate_limit_duration_in_minutes = 1
    rate_limit_threshold           = var.waf_rate_limit_per_minute

    match_condition {
      match_variable = "RequestUri"
      operator       = "RegEx"
      match_values   = [".*"]
    }
  }

  dynamic "managed_rule" {
    for_each = local.is_premium ? {
      "Microsoft_DefaultRuleSet"    = { version = "2.1", action = "Block" }
      "Microsoft_BotManagerRuleSet" = { version = "1.1", action = "Block" }
    } : {}

    content {
      type    = managed_rule.key
      version = managed_rule.value.version
      action  = managed_rule.value.action
    }
  }
}

resource "azurerm_cdn_frontdoor_security_policy" "this" {
  count = var.enable_waf ? 1 : 0

  name                     = "secpol-waf"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this.id

  security_policies {
    firewall {
      cdn_frontdoor_firewall_policy_id = azurerm_cdn_frontdoor_firewall_policy.this[0].id

      association {
        patterns_to_match = ["/*"]

        domain {
          cdn_frontdoor_domain_id = azurerm_cdn_frontdoor_endpoint.this.id
        }

        dynamic "domain" {
          for_each = local.custom_domain ? [1] : []

          content {
            cdn_frontdoor_domain_id = azurerm_cdn_frontdoor_custom_domain.this[0].id
          }
        }
      }
    }
  }
}
