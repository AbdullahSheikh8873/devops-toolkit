data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"
  acl_name    = "${local.name_prefix}-web-acl"

  # WAF only accepts log groups whose name starts with aws-waf-logs-.
  log_group_name = "aws-waf-logs-${local.name_prefix}"

  metric_prefix = replace(local.name_prefix, "-", "")
}

# ---------------------------------------------------------------------------
# Optional IP block list (evaluated first)
# ---------------------------------------------------------------------------
resource "aws_wafv2_ip_set" "blocked" {
  count = length(var.blocked_ip_cidrs) > 0 ? 1 : 0

  name               = "${local.name_prefix}-blocked-ips"
  description        = "Addresses blocked before any other rule."
  scope              = var.scope
  ip_address_version = "IPV4"
  addresses          = var.blocked_ip_cidrs
}

# ---------------------------------------------------------------------------
# Web ACL
# ---------------------------------------------------------------------------
resource "aws_wafv2_web_acl" "this" {
  #checkov:skip=CKV_AWS_192:AWSManagedRulesKnownBadInputsRuleSet (Log4j) is in the default managed_rule_groups; checkov cannot read rules built from a variable.
  #checkov:skip=CKV2_AWS_76:Log4j protection comes from AWSManagedRulesKnownBadInputsRuleSet in the default managed_rule_groups.
  name        = local.acl_name
  description = "Web ACL for ${local.name_prefix}: managed rule groups + rate limit."
  scope       = var.scope

  default_action {
    allow {}
  }

  dynamic "rule" {
    for_each = length(var.blocked_ip_cidrs) > 0 ? [1] : []

    content {
      name     = "blocked-ips"
      priority = 0

      action {
        block {}
      }

      statement {
        ip_set_reference_statement {
          arn = aws_wafv2_ip_set.blocked[0].arn
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = "${local.metric_prefix}BlockedIps"
        sampled_requests_enabled   = true
      }
    }
  }

  rule {
    name     = "rate-limit"
    priority = 1

    action {
      dynamic "block" {
        for_each = var.rate_limit_action == "block" ? [1] : []
        content {}
      }

      dynamic "count" {
        for_each = var.rate_limit_action == "count" ? [1] : []
        content {}
      }
    }

    statement {
      rate_based_statement {
        limit                 = var.rate_limit
        evaluation_window_sec = var.rate_limit_window_sec
        aggregate_key_type    = "IP"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.metric_prefix}RateLimit"
      sampled_requests_enabled   = true
    }
  }

  dynamic "rule" {
    for_each = var.managed_rule_groups

    content {
      name     = rule.key
      priority = rule.value.priority

      # "none" keeps each group's own block actions; "count" only observes.
      override_action {
        dynamic "none" {
          for_each = rule.value.count_only ? [] : [1]
          content {}
        }

        dynamic "count" {
          for_each = rule.value.count_only ? [1] : []
          content {}
        }
      }

      statement {
        managed_rule_group_statement {
          name        = rule.value.name
          vendor_name = rule.value.vendor_name
          version     = rule.value.version

          # Single rules switched to count, e.g. SizeRestrictions_BODY for upload endpoints.
          dynamic "rule_action_override" {
            for_each = toset(rule.value.rules_to_count)

            content {
              name = rule_action_override.value

              action_to_use {
                count {}
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = "${local.metric_prefix}${replace(title(replace(rule.key, "-", " ")), " ", "")}"
        sampled_requests_enabled   = true
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${local.metric_prefix}WebAcl"
    sampled_requests_enabled   = true
  }

  tags = {
    Name = local.acl_name
  }
}

# ---------------------------------------------------------------------------
# Logging to CloudWatch Logs
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "waf" {
  #checkov:skip=CKV_AWS_338:1-year retention is a cost decision; log_retention_days sets it (14 days by default).
  #checkov:skip=CKV_AWS_158:CloudWatch Logs encrypts with an AWS-owned key by default; log_kms_key_arn adds a customer-managed key.
  count = var.enable_logging ? 1 : 0

  name              = local.log_group_name
  retention_in_days = var.log_retention_days
  kms_key_id        = var.log_kms_key_arn
}

# WAF delivers through the log delivery service; this policy lets it write to
# aws-waf-logs-* groups of this account only.
data "aws_iam_policy_document" "log_delivery" {
  count = var.enable_logging ? 1 : 0

  statement {
    sid       = "AllowWafLogDelivery"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.waf[0].arn}:*"]

    principals {
      type        = "Service"
      identifiers = ["delivery.logs.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:${data.aws_partition.current.partition}:logs:${var.region}:${data.aws_caller_identity.current.account_id}:*"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_cloudwatch_log_resource_policy" "waf" {
  count = var.enable_logging ? 1 : 0

  policy_name     = "${local.name_prefix}-waf-log-delivery"
  policy_document = data.aws_iam_policy_document.log_delivery[0].json
}

resource "aws_wafv2_web_acl_logging_configuration" "this" {
  count = var.enable_logging ? 1 : 0

  resource_arn            = aws_wafv2_web_acl.this.arn
  log_destination_configs = [aws_cloudwatch_log_group.waf[0].arn]

  # Credentials and session cookies never reach the logs.
  redacted_fields {
    single_header {
      name = "authorization"
    }
  }

  redacted_fields {
    single_header {
      name = "cookie"
    }
  }

  dynamic "logging_filter" {
    for_each = var.log_only_blocked_and_counted ? [1] : []

    content {
      default_behavior = "DROP"

      filter {
        behavior    = "KEEP"
        requirement = "MEETS_ANY"

        condition {
          action_condition {
            action = "BLOCK"
          }
        }

        condition {
          action_condition {
            action = "COUNT"
          }
        }
      }
    }
  }

  depends_on = [aws_cloudwatch_log_resource_policy.waf]
}

# ---------------------------------------------------------------------------
# Associations (REGIONAL only: ALB, API Gateway REST stage, AppSync, Cognito)
# CloudFront takes the ACL ARN on the distribution instead (networking/cloudfront web_acl_arn).
# ---------------------------------------------------------------------------
resource "aws_wafv2_web_acl_association" "this" {
  for_each = var.scope == "REGIONAL" ? toset(var.associated_resource_arns) : toset([])

  resource_arn = each.value
  web_acl_arn  = aws_wafv2_web_acl.this.arn
}
