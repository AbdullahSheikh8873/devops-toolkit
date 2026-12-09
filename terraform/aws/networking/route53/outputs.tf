output "zone_id" {
  description = "Hosted zone ID. Input zone_id for networking/acm (DNS validation) and networking/api-gateway."
  value       = local.zone_id
}

output "zone_name" {
  description = "Domain of the hosted zone."
  value       = var.domain_name
}

output "name_servers" {
  description = "Name servers of the zone created here: set them at your registrar (empty when create_zone = false)."
  value       = try(aws_route53_zone.this[0].name_servers, [])
}

output "alias_record_fqdns" {
  description = "FQDNs of the alias records, keyed like alias_records."
  value       = { for k, r in aws_route53_record.alias : k => r.fqdn }
}

output "record_fqdns" {
  description = "FQDNs of the standard records, keyed like records."
  value       = { for k, r in aws_route53_record.this : k => r.fqdn }
}

output "health_check_ids" {
  description = "Health check IDs, keyed like health_checks."
  value       = { for k, h in aws_route53_health_check.this : k => h.id }
}
