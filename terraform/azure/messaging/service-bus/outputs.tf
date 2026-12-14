output "resource_group_name" {
  description = "Resource group of the namespace."
  value       = local.resource_group_name
}

output "namespace_id" {
  description = "Resource ID of the Service Bus namespace (role assignment scope, diagnostic settings target)."
  value       = azurerm_servicebus_namespace.this.id
}

output "namespace_name" {
  description = "Name of the namespace."
  value       = azurerm_servicebus_namespace.this.name
}

output "namespace_fqdn" {
  description = "Fully qualified namespace for Entra ID clients (ServiceBusClient(fully_qualified_namespace, DefaultAzureCredential()))."
  value       = "${azurerm_servicebus_namespace.this.name}.servicebus.windows.net"
}

output "queue_ids" {
  description = "Queue IDs keyed by name."
  value       = { for k, q in azurerm_servicebus_queue.this : k => q.id }
}

output "topic_ids" {
  description = "Topic IDs keyed by name."
  value       = { for k, t in azurerm_servicebus_topic.this : k => t.id }
}

output "subscription_ids" {
  description = "Subscription IDs keyed by <topic>/<subscription>."
  value       = { for k, s in azurerm_servicebus_subscription.this : k => s.id }
}

output "sas_rule_ids" {
  description = "IDs of the SAS rules keyed by <entity>/<send|listen>. Get a connection string with az servicebus queue authorization-rule keys list (no secrets are output)."
  value = merge(
    { for k, r in azurerm_servicebus_queue_authorization_rule.this : "queue:${k}" => r.id },
    { for k, r in azurerm_servicebus_topic_authorization_rule.this : "topic:${k}" => r.id },
  )
}
