locals {
  name_prefix = "${var.project}-${var.environment}"
}

# ---------------------------------------------------------------------------
# Certificate with DNS validation (renews automatically while the records exist)
# ---------------------------------------------------------------------------
resource "aws_acm_certificate" "this" {
  domain_name               = var.domain_name
  subject_alternative_names = var.subject_alternative_names
  validation_method         = "DNS"
  key_algorithm             = var.key_algorithm

  options {
    certificate_transparency_logging_preference = "ENABLED"
  }

  tags = {
    Name = "${local.name_prefix}-${replace(var.domain_name, "*.", "wildcard.")}"
  }

  lifecycle {
    # Replace without downtime: the new certificate exists before listeners switch to it.
    create_before_destroy = true
  }
}

# One CNAME per name on the certificate. Keyed by domain name because it is known at plan
# time; example.com and *.example.com share one record, hence allow_overwrite.
resource "aws_route53_record" "validation" {
  for_each = {
    for o in aws_acm_certificate.this.domain_validation_options : o.domain_name => {
      name   = o.resource_record_name
      type   = o.resource_record_type
      record = o.resource_record_value
    }
  }

  zone_id         = var.zone_id
  name            = each.value.name
  type            = each.value.type
  ttl             = 300
  records         = [each.value.record]
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "this" {
  count = var.wait_for_validation ? 1 : 0

  certificate_arn         = aws_acm_certificate.this.arn
  validation_record_fqdns = distinct([for r in aws_route53_record.validation : r.fqdn])

  timeouts {
    create = "45m"
  }
}
