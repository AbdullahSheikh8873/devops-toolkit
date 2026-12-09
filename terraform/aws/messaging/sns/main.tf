data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"
  topic_name  = "${local.name_prefix}-${var.name}"
}

# ---------------------------------------------------------------------------
# Topic and policy
# ---------------------------------------------------------------------------
resource "aws_sns_topic" "this" {
  name              = local.topic_name
  display_name      = coalesce(var.display_name, local.topic_name)
  kms_master_key_id = var.kms_key_id

  tags = {
    Name = local.topic_name
  }
}

data "aws_iam_policy_document" "topic" {
  # Same rights as the default topic policy, limited to this account.
  statement {
    sid = "AllowAccountManagement"
    actions = [
      "SNS:GetTopicAttributes",
      "SNS:SetTopicAttributes",
      "SNS:AddPermission",
      "SNS:RemovePermission",
      "SNS:DeleteTopic",
      "SNS:Subscribe",
      "SNS:ListSubscriptionsByTopic",
      "SNS:Publish",
    ]
    resources = [aws_sns_topic.this.arn]

    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }

  dynamic "statement" {
    for_each = length(var.publisher_service_principals) > 0 ? [1] : []

    content {
      sid       = "AllowServicePublish"
      actions   = ["SNS:Publish"]
      resources = [aws_sns_topic.this.arn]

      principals {
        type        = "Service"
        identifiers = var.publisher_service_principals
      }

      # Only on behalf of this account (confused-deputy protection).
      condition {
        test     = "StringEquals"
        variable = "aws:SourceAccount"
        values   = [data.aws_caller_identity.current.account_id]
      }
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["SNS:Publish"]
    resources = [aws_sns_topic.this.arn]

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

resource "aws_sns_topic_policy" "this" {
  arn    = aws_sns_topic.this.arn
  policy = data.aws_iam_policy_document.topic.json

  lifecycle {
    precondition {
      condition     = length(var.publisher_service_principals) == 0 || var.kms_key_id != "alias/aws/sns"
      error_message = "AWS services cannot publish to a topic encrypted with alias/aws/sns. Set kms_key_id to a customer-managed key that allows them (or null)."
    }
  }
}

# ---------------------------------------------------------------------------
# Subscriptions
# ---------------------------------------------------------------------------
resource "aws_sns_topic_subscription" "email" {
  for_each = toset(var.email_subscriptions)

  topic_arn = aws_sns_topic.this.arn
  protocol  = "email"
  endpoint  = each.value
}

resource "aws_sns_topic_subscription" "sqs" {
  for_each = var.sqs_subscriptions

  topic_arn            = aws_sns_topic.this.arn
  protocol             = "sqs"
  endpoint             = each.value.queue_arn
  raw_message_delivery = each.value.raw_message_delivery
  filter_policy        = each.value.filter_policy
}

resource "aws_lambda_permission" "sns" {
  for_each = var.lambda_subscriptions

  statement_id  = "AllowSns-${local.topic_name}"
  action        = "lambda:InvokeFunction"
  function_name = each.value.function_arn
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.this.arn
}

resource "aws_sns_topic_subscription" "lambda" {
  for_each = var.lambda_subscriptions

  topic_arn     = aws_sns_topic.this.arn
  protocol      = "lambda"
  endpoint      = each.value.function_arn
  filter_policy = each.value.filter_policy

  depends_on = [aws_lambda_permission.sns]
}
