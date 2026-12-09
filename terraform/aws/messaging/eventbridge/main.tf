data "aws_caller_identity" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"
  base_name   = "${local.name_prefix}-${var.name}"

  event_pattern = coalesce(var.event_pattern, jsonencode({
    source        = ["${var.project}.orders"]
    "detail-type" = ["OrderPlaced"]
  }))

  # Only the targets that were set; keys are fixed so plans stay stable.
  targets = {
    for k, v in {
      lambda = var.lambda_target_arn
      sqs    = var.sqs_target_arn
      sns    = var.sns_target_arn
    } : k => v if v != null
  }
}

# ---------------------------------------------------------------------------
# Custom event bus
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_event_bus" "this" {
  name               = local.base_name
  description        = "Application events of ${local.name_prefix}"
  kms_key_identifier = var.kms_key_arn
}

resource "aws_cloudwatch_event_archive" "this" {
  count = var.enable_archive ? 1 : 0

  name               = local.base_name
  description        = "All events on ${local.base_name}, for replay"
  event_source_arn   = aws_cloudwatch_event_bus.this.arn
  retention_days     = var.archive_retention_days
  kms_key_identifier = var.kms_key_arn
}

# ---------------------------------------------------------------------------
# Rule with an event pattern, and its targets
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_event_rule" "this" {
  name           = "${local.base_name}-rule"
  description    = "Routes matching events on ${local.base_name} to the targets"
  event_bus_name = aws_cloudwatch_event_bus.this.name
  event_pattern  = local.event_pattern
  state          = "ENABLED"
}

resource "aws_cloudwatch_event_target" "this" {
  for_each = local.targets

  rule           = aws_cloudwatch_event_rule.this.name
  event_bus_name = aws_cloudwatch_event_bus.this.name
  target_id      = each.key
  arn            = each.value

  retry_policy {
    maximum_event_age_in_seconds = var.maximum_event_age_in_seconds
    maximum_retry_attempts       = var.maximum_retry_attempts
  }

  dynamic "dead_letter_config" {
    for_each = var.enable_dlq ? [1] : []

    content {
      arn = aws_sqs_queue.dlq[0].arn
    }
  }
}

# SQS and SNS targets are allowed through their own resource policies
# (messaging/sqs eventbridge_rule_arns, messaging/sns publisher_service_principals).
resource "aws_lambda_permission" "events" {
  count = var.lambda_target_arn != null ? 1 : 0

  statement_id  = "AllowEventBridge-${aws_cloudwatch_event_rule.this.name}"
  action        = "lambda:InvokeFunction"
  function_name = var.lambda_target_arn
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.this.arn
}

# ---------------------------------------------------------------------------
# Dead-letter queue for undeliverable events
# ---------------------------------------------------------------------------
resource "aws_sqs_queue" "dlq" {
  count = var.enable_dlq ? 1 : 0

  name                      = "${local.base_name}-dlq"
  message_retention_seconds = 1209600 # 14 days, the maximum
  sqs_managed_sse_enabled   = true

  tags = {
    Name = "${local.base_name}-dlq"
  }
}

data "aws_iam_policy_document" "dlq" {
  count = var.enable_dlq ? 1 : 0

  statement {
    sid       = "AllowRuleDeadLetters"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.dlq[0].arn]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.this.arn]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["sqs:*"]
    resources = [aws_sqs_queue.dlq[0].arn]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_sqs_queue_policy" "dlq" {
  count = var.enable_dlq ? 1 : 0

  queue_url = aws_sqs_queue.dlq[0].id
  policy    = data.aws_iam_policy_document.dlq[0].json
}
