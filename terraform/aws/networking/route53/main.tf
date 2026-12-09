locals {
  name_prefix = "${var.project}-${var.environment}"
  zone_id     = var.create_zone ? aws_route53_zone.this[0].zone_id : data.aws_route53_zone.existing[0].zone_id
}

# ---------------------------------------------------------------------------
# Public hosted zone: created here, or an existing one you name explicitly
# ---------------------------------------------------------------------------
resource "aws_route53_zone" "this" {
  #checkov:skip=CKV2_AWS_38:DNSSEC needs a KMS key in us-east-1 and a DS record at the registrar; enable it deliberately per domain.
  #checkov:skip=CKV2_AWS_39:Query logging needs a CloudWatch log group in us-east-1 and adds cost; out of scope for a template.
  count = var.create_zone ? 1 : 0

  name          = var.domain_name
  comment       = "Public zone for ${var.domain_name} (${local.name_prefix}), managed by Terraform"
  force_destroy = var.force_destroy

  tags = {
    Name = var.domain_name
  }
}

data "aws_route53_zone" "existing" {
  count = var.create_zone ? 0 : 1

  name         = var.domain_name
  private_zone = false
}

# ---------------------------------------------------------------------------
# Alias records (ALB, NLB, CloudFront, API Gateway, S3 website ...)
# ---------------------------------------------------------------------------
resource "aws_route53_record" "alias" {
  for_each = var.alias_records

  zone_id = local.zone_id
  name    = each.value.name == "" ? var.domain_name : "${each.value.name}.${var.domain_name}"
  type    = each.value.type

  alias {
    name                   = each.value.dns_name
    zone_id                = each.value.zone_id
    evaluate_target_health = each.value.evaluate_target_health
  }
}

# ---------------------------------------------------------------------------
# Standard records (CNAME, TXT, MX ...)
# ---------------------------------------------------------------------------
resource "aws_route53_record" "this" {
  for_each = var.records

  zone_id = local.zone_id
  name    = each.value.name == "" ? var.domain_name : "${each.value.name}.${var.domain_name}"
  type    = each.value.type
  ttl     = each.value.ttl
  records = each.value.records
}

# ---------------------------------------------------------------------------
# Health checks
# ---------------------------------------------------------------------------
resource "aws_route53_health_check" "this" {
  for_each = var.health_checks

  fqdn              = each.value.fqdn
  type              = each.value.type
  port              = coalesce(each.value.port, contains(["HTTPS", "HTTPS_STR_MATCH"], each.value.type) ? 443 : 80)
  resource_path     = each.value.type == "TCP" ? null : each.value.resource_path
  failure_threshold = each.value.failure_threshold
  request_interval  = each.value.request_interval
  enable_sni        = contains(["HTTPS", "HTTPS_STR_MATCH"], each.value.type) ? true : null

  tags = {
    Name = "${local.name_prefix}-${each.key}"
  }
}
