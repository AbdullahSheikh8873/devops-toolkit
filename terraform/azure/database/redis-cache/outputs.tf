output "resource_group_name" {
  description = "Resource group of the cache."
  value       = local.resource_group_name
}

output "cache_id" {
  description = "Resource ID of the cache (target for diagnostic settings and metric alerts)."
  value       = local.is_redis_cache ? azurerm_redis_cache.this[0].id : azurerm_managed_redis.this[0].id
}

output "cache_name" {
  description = "Name of the cache."
  value       = local.cache_name
}

output "hostname" {
  description = "Host name clients connect to."
  value       = local.is_redis_cache ? azurerm_redis_cache.this[0].hostname : azurerm_managed_redis.this[0].hostname
}

output "port" {
  description = "TLS port (6380 for Azure Cache for Redis, 10000 for Azure Managed Redis). Plain-text ports are closed."
  value       = local.is_redis_cache ? azurerm_redis_cache.this[0].ssl_port : azurerm_managed_redis.this[0].default_database[0].port
}

output "cache_type" {
  description = "redis_cache or managed_redis."
  value       = var.cache_type
}
