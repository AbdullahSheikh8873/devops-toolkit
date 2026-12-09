# ---------------------------------------------------------------------------
# EventBridge Scheduler example: invoke a target on a rate / cron schedule
# ---------------------------------------------------------------------------
locals {
  schedule_target_key = var.schedule.target != null ? var.schedule.target : try(
    [for k in ["lambda", "sqs", "sns"] : k if contains(keys(local.targets), k)][0], null
  )
  create_schedule = var.enable_schedule && local.schedule_target_key != null

  schedule_actions = {
    lambda = ["lambda:InvokeFunction"]
    sqs    = ["sqs:SendMessage"]
    sns    = ["sns:Publish"]
  }

  schedule_input = coalesce(var.schedule.input, jsonencode({
    source  = "${local.base_name}-schedule"
    message = "Hello from EventBridge Scheduler"
  }))
}

resource "aws_scheduler_schedule_group" "this" {
  count = local.create_schedule ? 1 : 0

  name = local.base_name
}

data "aws_iam_policy_document" "scheduler_assume" {
  count = local.create_schedule ? 1 : 0

  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  count = local.create_schedule ? 1 : 0

  name               = "${local.base_name}-scheduler"
  description        = "Lets EventBridge Scheduler invoke the ${local.schedule_target_key} target of ${local.base_name}."
  assume_role_policy = data.aws_iam_policy_document.scheduler_assume[0].json
}

data "aws_iam_policy_document" "scheduler" {
  count = local.create_schedule ? 1 : 0

  statement {
    sid       = "InvokeTarget"
    actions   = local.schedule_actions[local.schedule_target_key]
    resources = [local.targets[local.schedule_target_key]]
  }

  dynamic "statement" {
    for_each = var.enable_dlq ? [1] : []

    content {
      sid       = "SendToDeadLetterQueue"
      actions   = ["sqs:SendMessage"]
      resources = [aws_sqs_queue.dlq[0].arn]
    }
  }

  dynamic "statement" {
    for_each = var.kms_key_arn != null ? [1] : []

    content {
      sid       = "UseScheduleKey"
      actions   = ["kms:Decrypt"]
      resources = [var.kms_key_arn]
    }
  }
}

resource "aws_iam_role_policy" "scheduler" {
  count = local.create_schedule ? 1 : 0

  name   = "invoke-target"
  role   = aws_iam_role.scheduler[0].id
  policy = data.aws_iam_policy_document.scheduler[0].json
}

resource "aws_scheduler_schedule" "this" {
  count = local.create_schedule ? 1 : 0

  name                         = "${local.base_name}-schedule"
  group_name                   = aws_scheduler_schedule_group.this[0].name
  description                  = "Sample schedule invoking the ${local.schedule_target_key} target"
  schedule_expression          = var.schedule.expression
  schedule_expression_timezone = var.schedule.timezone
  kms_key_arn                  = var.kms_key_arn
  state                        = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = local.targets[local.schedule_target_key]
    role_arn = aws_iam_role.scheduler[0].arn
    input    = local.schedule_input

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

  lifecycle {
    precondition {
      condition     = contains(keys(local.targets), local.schedule_target_key)
      error_message = "schedule.target names a target whose ARN is not set (lambda_target_arn, sqs_target_arn or sns_target_arn)."
    }
  }

  depends_on = [aws_iam_role_policy.scheduler]
}
