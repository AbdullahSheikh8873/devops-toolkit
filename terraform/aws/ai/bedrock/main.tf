data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"
  account_id  = data.aws_caller_identity.current.account_id
  partition   = data.aws_partition.current.partition

  # Cross-region inference profile IDs start with a geography prefix ("us.", "eu.", "global.", ...).
  # They need the profile ARN plus the foundation model ARN in every region the profile routes to.
  geo_prefixes = ["us.", "us-gov.", "eu.", "apac.", "jp.", "au.", "ca.", "global."]

  model_resources = flatten([
    for id in var.model_ids : (
      anytrue([for p in local.geo_prefixes : startswith(id, p)]) ? [
        "arn:${local.partition}:bedrock:${var.region}:${local.account_id}:inference-profile/${id}",
        "arn:${local.partition}:bedrock:*::foundation-model/${join(".", slice(split(".", id), 1, length(split(".", id))))}",
        # global. profiles route to models without a region in the ARN.
        "arn:${local.partition}:bedrock:::foundation-model/${join(".", slice(split(".", id), 1, length(split(".", id))))}",
        ] : [
        "arn:${local.partition}:bedrock:${var.region}::foundation-model/${id}",
      ]
    )
  ])

  guardrail_version_arn = "${aws_bedrock_guardrail.this.guardrail_arn}:${aws_bedrock_guardrail_version.this.version}"
}

# ---------------------------------------------------------------------------
# Guardrail
# ---------------------------------------------------------------------------
resource "aws_bedrock_guardrail" "this" {
  name                      = "${local.name_prefix}-guardrail"
  description               = "Content filters, denied topics and PII handling for ${local.name_prefix}."
  blocked_input_messaging   = var.blocked_input_message
  blocked_outputs_messaging = var.blocked_output_message
  kms_key_arn               = var.guardrail_kms_key_arn

  content_policy_config {
    dynamic "filters_config" {
      for_each = var.content_filters

      content {
        type            = filters_config.key
        input_strength  = filters_config.value.input_strength
        output_strength = filters_config.value.output_strength
      }
    }
  }

  dynamic "topic_policy_config" {
    for_each = length(var.denied_topics) > 0 ? [1] : []

    content {
      dynamic "topics_config" {
        for_each = var.denied_topics

        content {
          name       = topics_config.key
          type       = "DENY"
          definition = topics_config.value.definition
          examples   = topics_config.value.examples
        }
      }
    }
  }

  dynamic "sensitive_information_policy_config" {
    for_each = length(var.pii_entities) + length(var.regex_filters) > 0 ? [1] : []

    content {
      dynamic "pii_entities_config" {
        for_each = var.pii_entities

        content {
          type   = pii_entities_config.key
          action = pii_entities_config.value
        }
      }

      dynamic "regexes_config" {
        for_each = var.regex_filters

        content {
          name        = regexes_config.key
          description = regexes_config.value.description
          pattern     = regexes_config.value.pattern
          action      = regexes_config.value.action
        }
      }
    }
  }

  dynamic "word_policy_config" {
    for_each = var.enable_profanity_filter || length(var.blocked_words) > 0 ? [1] : []

    content {
      dynamic "managed_word_lists_config" {
        for_each = var.enable_profanity_filter ? [1] : []

        content {
          type = "PROFANITY"
        }
      }

      dynamic "words_config" {
        for_each = toset(var.blocked_words)

        content {
          text = words_config.value
        }
      }
    }
  }

  tags = {
    Name = "${local.name_prefix}-guardrail"
  }
}

# Immutable snapshot that applications reference. A new version is published
# whenever the guardrail changes; old versions are kept for rollback.
resource "aws_bedrock_guardrail_version" "this" {
  guardrail_arn = aws_bedrock_guardrail.this.guardrail_arn
  description   = "Published by Terraform"
  skip_destroy  = true

  lifecycle {
    replace_triggered_by = [aws_bedrock_guardrail.this]
  }
}

# ---------------------------------------------------------------------------
# Invoke policy + role
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "invoke" {
  statement {
    sid       = "InvokeAllowedModels"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = local.model_resources
  }

  # Optional hard rule: model calls without this guardrail version are denied.
  dynamic "statement" {
    for_each = var.enforce_guardrail ? [1] : []

    content {
      sid       = "DenyCallsWithoutGuardrail"
      effect    = "Deny"
      actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
      resources = local.model_resources

      condition {
        test     = "StringNotEquals"
        variable = "bedrock:GuardrailIdentifier"
        values   = [local.guardrail_version_arn]
      }
    }
  }

  statement {
    sid       = "ApplyGuardrail"
    actions   = ["bedrock:ApplyGuardrail"]
    resources = [aws_bedrock_guardrail.this.guardrail_arn]
  }

  dynamic "statement" {
    for_each = var.guardrail_kms_key_arn != null ? [1] : []

    content {
      sid       = "DecryptGuardrail"
      actions   = ["kms:Decrypt"]
      resources = [var.guardrail_kms_key_arn]
    }
  }
}

resource "aws_iam_policy" "invoke" {
  name        = "${local.name_prefix}-bedrock-invoke"
  description = "Invoke the allowed Bedrock models and apply the ${local.name_prefix} guardrail."
  policy      = data.aws_iam_policy_document.invoke.json
}

data "aws_iam_policy_document" "invoke_assume" {
  dynamic "statement" {
    for_each = length(var.role_trusted_services) > 0 ? [1] : []

    content {
      sid     = "TrustedServices"
      actions = ["sts:AssumeRole"]

      principals {
        type        = "Service"
        identifiers = var.role_trusted_services
      }

      condition {
        test     = "StringEquals"
        variable = "aws:SourceAccount"
        values   = [local.account_id]
      }
    }
  }

  dynamic "statement" {
    for_each = length(var.role_trusted_principal_arns) > 0 ? [1] : []

    content {
      sid     = "TrustedPrincipals"
      actions = ["sts:AssumeRole"]

      principals {
        type        = "AWS"
        identifiers = var.role_trusted_principal_arns
      }
    }
  }
}

resource "aws_iam_role" "invoke" {
  count = var.create_role ? 1 : 0

  name               = "${local.name_prefix}-bedrock-invoke"
  description        = "Application role that may call the allowed Bedrock models."
  assume_role_policy = data.aws_iam_policy_document.invoke_assume.json

  lifecycle {
    precondition {
      condition     = length(var.role_trusted_services) + length(var.role_trusted_principal_arns) > 0
      error_message = "create_role needs role_trusted_services or role_trusted_principal_arns."
    }
  }
}

resource "aws_iam_role_policy_attachment" "invoke" {
  count = var.create_role ? 1 : 0

  role       = aws_iam_role.invoke[0].name
  policy_arn = aws_iam_policy.invoke.arn
}
