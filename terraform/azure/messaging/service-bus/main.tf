locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  # Namespace names are global (<name>.servicebus.windows.net), 6-50 chars.
  namespace_name = "sbns-${local.name_suffix}-${random_string.suffix.result}"

  topic_subscriptions = merge([
    for t_name, t in var.topics : {
      for s_name, s in t.subscriptions : "${t_name}/${s_name}" => merge(s, { topic = t_name, name = s_name })
    }
  ]...)

  # Least privilege SAS: one send-only and one listen-only rule per entity, never Manage.
  queue_rules = var.create_sas_rules ? merge([
    for q in keys(var.queues) : {
      "${q}/send"   = { queue = q, name = "send", send = true, listen = false }
      "${q}/listen" = { queue = q, name = "listen", send = false, listen = true }
    }
  ]...) : {}

  topic_rules = var.create_sas_rules ? merge([
    for t in keys(var.topics) : {
      "${t}/send"   = { topic = t, name = "send", send = true, listen = false }
      "${t}/listen" = { topic = t, name = "listen", send = false, listen = true }
    }
  ]...) : {}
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

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-sb")
  location = var.location
  tags     = local.common_tags
}

# Namespace deletion drops every queued message; this is a dev starting point,
# add prevent_destroy (or a management lock) for production.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_servicebus_namespace" "this" {
  #checkov:skip=CKV_AZURE_201:Customer-managed keys need the Premium tier (~$677/month) and a Key Vault key; data is encrypted at rest with Microsoft-managed keys.
  #checkov:skip=CKV_AZURE_199:Double (infrastructure) encryption is a Premium + customer-managed key feature.
  #checkov:skip=CKV_AZURE_204:Network isolation (private endpoints / IP firewall) needs Premium; access needs a SAS rule or an Entra ID data role.
  #checkov:skip=CKV_AZURE_203:Local (SAS) auth is a variable (default on) because the template creates entity-scoped send/listen SAS rules; set local_auth_enabled = false for Entra ID only.
  name                          = local.namespace_name
  resource_group_name           = local.resource_group_name
  location                      = var.location
  sku                           = var.sku
  capacity                      = var.sku == "Premium" ? var.premium_messaging_units : 0
  premium_messaging_partitions  = var.sku == "Premium" ? 1 : 0
  minimum_tls_version           = "1.2"
  local_auth_enabled            = var.local_auth_enabled
  public_network_access_enabled = true

  identity {
    type = "SystemAssigned"
  }

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Queues
# ---------------------------------------------------------------------------
# Queues are recreated empty by the next apply; messages are transient by design.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_servicebus_queue" "this" {
  for_each = var.queues

  name                                 = each.key
  namespace_id                         = azurerm_servicebus_namespace.this.id
  max_delivery_count                   = each.value.max_delivery_count
  lock_duration                        = each.value.lock_duration
  default_message_ttl                  = each.value.default_message_ttl
  dead_lettering_on_message_expiration = each.value.dead_lettering_on_message_expiration
  requires_session                     = each.value.requires_session
  requires_duplicate_detection         = each.value.requires_duplicate_detection
  max_size_in_megabytes                = each.value.max_size_in_megabytes
  batched_operations_enabled           = true
}

# ---------------------------------------------------------------------------
# Topics and subscriptions (Standard / Premium only)
# ---------------------------------------------------------------------------
# Topics are recreated empty by the next apply; messages are transient by design.
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_servicebus_topic" "this" {
  for_each = var.topics

  name                         = each.key
  namespace_id                 = azurerm_servicebus_namespace.this.id
  default_message_ttl          = each.value.default_message_ttl
  requires_duplicate_detection = each.value.requires_duplicate_detection
  max_size_in_megabytes        = each.value.max_size_in_megabytes
  support_ordering             = each.value.support_ordering
  batched_operations_enabled   = true
}

resource "azurerm_servicebus_subscription" "this" {
  for_each = local.topic_subscriptions

  name                                 = each.value.name
  topic_id                             = azurerm_servicebus_topic.this[each.value.topic].id
  max_delivery_count                   = each.value.max_delivery_count
  lock_duration                        = each.value.lock_duration
  default_message_ttl                  = each.value.default_message_ttl
  dead_lettering_on_message_expiration = each.value.dead_lettering_on_message_expiration
  requires_session                     = each.value.requires_session
  batched_operations_enabled           = true
}

# ---------------------------------------------------------------------------
# Least-privilege SAS rules (entity scope, Send or Listen, never Manage)
# ---------------------------------------------------------------------------
resource "azurerm_servicebus_queue_authorization_rule" "this" {
  for_each = local.queue_rules

  name     = each.value.name
  queue_id = azurerm_servicebus_queue.this[each.value.queue].id
  send     = each.value.send
  listen   = each.value.listen
  manage   = false
}

resource "azurerm_servicebus_topic_authorization_rule" "this" {
  for_each = local.topic_rules

  name     = each.value.name
  topic_id = azurerm_servicebus_topic.this[each.value.topic].id
  send     = each.value.send
  listen   = each.value.listen
  manage   = false
}

# ---------------------------------------------------------------------------
# Entra ID data roles (preferred over SAS)
# ---------------------------------------------------------------------------
resource "azurerm_role_assignment" "this" {
  for_each = var.role_assignments

  scope                = each.value.queue != null ? azurerm_servicebus_queue.this[each.value.queue].id : (each.value.topic != null ? azurerm_servicebus_topic.this[each.value.topic].id : azurerm_servicebus_namespace.this.id)
  role_definition_name = each.value.role
  principal_id         = each.value.principal_id
}
