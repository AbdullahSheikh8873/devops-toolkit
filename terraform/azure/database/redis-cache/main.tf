data "azurerm_client_config" "current" {}

locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  # Cache names are global (<name>.redis.cache.windows.net / <name>.<region>.redis.azure.net).
  cache_name       = "redis-${local.name_suffix}-${random_string.suffix.result}"
  is_redis_cache   = var.cache_type == "redis_cache"
  is_managed_redis = var.cache_type == "managed_redis"
  is_premium       = var.sku_name == "Premium"

  data_owners = merge(
    { for id in var.data_owner_principal_ids : id => id },
    var.grant_current_principal_access ? { current = data.azurerm_client_config.current.object_id } : {}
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

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-redis")
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# Azure Cache for Redis (classic, default)
# ---------------------------------------------------------------------------
resource "azurerm_redis_cache" "this" {
  #checkov:skip=CKV_AZURE_89:Basic/Standard caches cannot be VNet-injected; access needs TLS plus an Entra token or key. Add a private endpoint and disable public access for production.
  #checkov:skip=CKV_AZURE_230:Basic C0 (single node, no replica) is the cheapest practice default; sku_name = "Standard" adds the replica and SLA.
  count = local.is_redis_cache ? 1 : 0

  name                = local.cache_name
  resource_group_name = local.resource_group_name
  location            = var.location
  sku_name            = var.sku_name
  family              = local.is_premium ? "P" : "C"
  capacity            = var.capacity
  redis_version       = "6"
  zones               = local.is_premium ? var.zones : null

  # TLS 1.2 only on port 6380; the plain-text port 6379 stays closed.
  minimum_tls_version           = "1.2"
  non_ssl_port_enabled          = false
  public_network_access_enabled = true

  access_keys_authentication_enabled = var.access_keys_authentication_enabled

  redis_configuration {
    active_directory_authentication_enabled = true
    maxmemory_policy                        = var.maxmemory_policy
  }

  patch_schedule {
    day_of_week    = "Sunday"
    start_hour_utc = 2
  }

  tags = local.common_tags
}

# Entra ID data access ("Data Owner" built-in access policy).
resource "azurerm_redis_cache_access_policy_assignment" "this" {
  for_each = local.is_redis_cache ? local.data_owners : {}

  name               = "owner-${substr(sha1(each.key), 0, 8)}"
  redis_cache_id     = azurerm_redis_cache.this[0].id
  access_policy_name = "Data Owner"
  object_id          = each.value
  object_id_alias    = each.key == "current" ? "terraform-deployer" : "principal-${substr(each.value, 0, 8)}"
}

# ---------------------------------------------------------------------------
# Azure Managed Redis (newer service, cache_type = "managed_redis")
# ---------------------------------------------------------------------------
resource "azurerm_managed_redis" "this" {
  count = local.is_managed_redis ? 1 : 0

  name                      = local.cache_name
  resource_group_name       = local.resource_group_name
  location                  = var.location
  sku_name                  = var.managed_redis_sku_name
  high_availability_enabled = var.managed_redis_high_availability_enabled
  public_network_access     = "Enabled"
  tags                      = local.common_tags

  default_database {
    access_keys_authentication_enabled = var.access_keys_authentication_enabled
    client_protocol                    = "Encrypted"
    # EnterpriseCluster: one endpoint for non-cluster-aware clients.
    clustering_policy = "EnterpriseCluster"
    eviction_policy   = "VolatileLRU"
  }
}

resource "azurerm_managed_redis_access_policy_assignment" "this" {
  for_each = local.is_managed_redis ? local.data_owners : {}

  managed_redis_id = azurerm_managed_redis.this[0].id
  object_id        = each.value
}
