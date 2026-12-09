locals {
  name_prefix = "${var.project}-${var.environment}"
  bucket_name = coalesce(var.bucket_name, "${local.name_prefix}-site-${random_id.bucket_suffix.hex}")
  origin_id   = "s3-${local.bucket_name}"
  custom_cert = var.acm_certificate_arn != null
}

# AWS managed cache policy: long TTLs, gzip/brotli, no cookies/headers/query strings in the key.
data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

# ---------------------------------------------------------------------------
# Origin Access Control: CloudFront signs S3 requests (SigV4); replaces the legacy OAI
# ---------------------------------------------------------------------------
resource "aws_cloudfront_origin_access_control" "this" {
  name                              = "${local.name_prefix}-s3-oac"
  description                       = "Signed access from CloudFront to ${local.bucket_name}"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# ---------------------------------------------------------------------------
# Security headers on every response
# ---------------------------------------------------------------------------
resource "aws_cloudfront_response_headers_policy" "security" {
  #checkov:skip=CKV_AWS_259:HSTS is enforced (2 years, includeSubDomains); the preload flag is opt-in via hsts_preload because leaving the browser preload list takes months.
  name    = "${local.name_prefix}-security-headers"
  comment = "HSTS, nosniff, frame denial, referrer policy and CSP"

  security_headers_config {
    strict_transport_security {
      access_control_max_age_sec = 63072000 # 2 years
      include_subdomains         = true
      preload                    = var.hsts_preload
      override                   = true
    }

    content_type_options {
      override = true
    }

    frame_options {
      frame_option = "DENY"
      override     = true
    }

    referrer_policy {
      referrer_policy = "strict-origin-when-cross-origin"
      override        = true
    }

    xss_protection {
      protection = true
      mode_block = true
      override   = true
    }

    dynamic "content_security_policy" {
      for_each = var.content_security_policy == null ? [] : [1]

      content {
        content_security_policy = var.content_security_policy
        override                = true
      }
    }
  }
}

# ---------------------------------------------------------------------------
# Distribution
# ---------------------------------------------------------------------------
resource "aws_cloudfront_distribution" "this" {
  #checkov:skip=CKV_AWS_68:WAF costs at least ~$5/month; attach one from security/waf with web_acl_arn.
  #checkov:skip=CKV_AWS_86:Standard logging needs an ACL-enabled log bucket or a log delivery setup; out of scope for the template.
  #checkov:skip=CKV_AWS_310:A single S3 origin has nothing to fail over to.
  #checkov:skip=CKV_AWS_374:Geo restriction is a business decision; geo_restriction configures it.
  #checkov:skip=CKV2_AWS_32:The response headers policy is attached through response_headers_policy_id.
  #checkov:skip=CKV2_AWS_42:The default *.cloudfront.net certificate is used until aliases and acm_certificate_arn are set.
  #checkov:skip=CKV2_AWS_47:Log4j protection comes with the WAF managed rules attached through web_acl_arn.
  enabled             = true
  comment             = "${local.name_prefix} static site from ${local.bucket_name}"
  default_root_object = var.default_root_object
  price_class         = var.price_class
  http_version        = "http2and3"
  is_ipv6_enabled     = true
  aliases             = var.aliases
  web_acl_id          = var.web_acl_arn

  origin {
    origin_id                = local.origin_id
    domain_name              = aws_s3_bucket.site.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.this.id
  }

  default_cache_behavior {
    target_origin_id           = local.origin_id
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD", "OPTIONS"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.optimized.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.security.id
  }

  dynamic "custom_error_response" {
    for_each = var.spa_mode ? [403, 404] : []

    content {
      error_code            = custom_error_response.value
      response_code         = 200
      response_page_path    = "/${var.default_root_object}"
      error_caching_min_ttl = 10
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = var.geo_restriction.type
      locations        = var.geo_restriction.locations
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = local.custom_cert ? null : true
    acm_certificate_arn            = var.acm_certificate_arn
    ssl_support_method             = local.custom_cert ? "sni-only" : null
    minimum_protocol_version       = local.custom_cert ? var.minimum_protocol_version : "TLSv1.2_2021"
  }

  tags = {
    Name = "${local.name_prefix}-cdn"
  }
}
