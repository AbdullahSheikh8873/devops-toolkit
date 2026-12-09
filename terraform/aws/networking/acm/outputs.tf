output "certificate_arn" {
  description = "Certificate ARN (validated when wait_for_validation = true). Input certificate_arn for networking/alb, nlb, cloudfront (us-east-1 only) and api-gateway."
  value       = var.wait_for_validation ? aws_acm_certificate_validation.this[0].certificate_arn : aws_acm_certificate.this.arn
}

output "domain_name" {
  description = "Primary domain of the certificate."
  value       = aws_acm_certificate.this.domain_name
}

output "subject_alternative_names" {
  description = "All names covered by the certificate."
  value       = aws_acm_certificate.this.subject_alternative_names
}

output "status" {
  description = "Certificate status at the end of the apply (ISSUED, PENDING_VALIDATION ...)."
  value       = aws_acm_certificate.this.status
}

output "validation_record_fqdns" {
  description = "DNS validation records created in the hosted zone (keep them: ACM uses them for automatic renewal)."
  value       = distinct([for r in aws_route53_record.validation : r.fqdn])
}

output "region" {
  description = "Region of the certificate (must match the region of the resource that uses it; us-east-1 for CloudFront)."
  value       = var.region
}
