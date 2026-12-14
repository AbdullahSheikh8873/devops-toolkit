output "resource_group_name" {
  description = "Resource group of the load balancer."
  value       = local.resource_group_name
}

output "load_balancer_id" {
  description = "Resource ID of the load balancer."
  value       = azurerm_lb.this.id
}

output "load_balancer_name" {
  description = "Name of the load balancer."
  value       = azurerm_lb.this.name
}

output "frontend_ip_address" {
  description = "Frontend IP: the static public IP (public load balancer) or the private IP (internal load balancer)."
  value       = local.is_public ? azurerm_public_ip.lb[0].ip_address : azurerm_lb.this.private_ip_address
}

output "frontend_fqdn" {
  description = "FQDN of the public IP when domain_name_label is set, otherwise null."
  value       = try(azurerm_public_ip.lb[0].fqdn, null)
}

output "backend_address_pool_id" {
  description = "Backend pool ID. Input load_balancer_backend_address_pool_ids for compute/vmss: terraform output -raw backend_address_pool_id"
  value       = azurerm_lb_backend_address_pool.this.id
}

output "health_probe_id" {
  description = "Health probe ID. Input health_probe_id for rolling upgrades in compute/vmss (Uniform)."
  value       = azurerm_lb_probe.this.id
}

output "ssh_nat_frontend_ports" {
  description = "Frontend port range of the SSH NAT rule (backend N = start + N), or null when enable_ssh_nat_rule = false."
  value       = var.enable_ssh_nat_rule ? "${azurerm_lb_nat_rule.ssh[0].frontend_port_start}-${azurerm_lb_nat_rule.ssh[0].frontend_port_end}" : null
}
