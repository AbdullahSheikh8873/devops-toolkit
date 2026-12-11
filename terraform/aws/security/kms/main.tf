data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

data "aws_region" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"
  alias_name  = "alias/${local.name_prefix}-${var.name}"
  account_id  = data.aws_caller_identity.current.account_id
  partition   = data.aws_partition.current.partition
  region      = data.aws_region.current.region

  # CloudWatch Logs is the one common service that identifies itself through the
  # encryption context instead of aws:SourceAccount, so it gets its own statement.
  logs_principal           = "logs.${local.region}.amazonaws.com"
  use_logs                 = contains(var.service_principals, local.logs_principal)
  other_service_principals = [for p in var.service_principals : p if p != local.logs_principal]
}

# ---------------------------------------------------------------------------
# Key policy
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "key" {
  #checkov:skip=CKV_AWS_109:In a key policy "*" means this key only; account-root access is the AWS default that prevents an unmanageable key.
  #checkov:skip=CKV_AWS_111:In a key policy "*" means this key only; write access is limited to the listed principals.
  #checkov:skip=CKV_AWS_356:Key policies must use "*" as the resource (it refers to the key itself).
  # Without this statement the key could become unmanageable; IAM policies in this
  # account then decide who may use it, on top of the explicit grants below.
  statement {
    sid       = "EnableIamPolicies"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }

  dynamic "statement" {
    for_each = length(var.admin_principal_arns) > 0 ? [1] : []

    content {
      sid = "KeyAdministrators"
      actions = [
        "kms:Create*",
        "kms:Describe*",
        "kms:Enable*",
        "kms:List*",
        "kms:Put*",
        "kms:Update*",
        "kms:Revoke*",
        "kms:Disable*",
        "kms:Get*",
        "kms:Delete*",
        "kms:TagResource",
        "kms:UntagResource",
        "kms:ScheduleKeyDeletion",
        "kms:CancelKeyDeletion",
        "kms:RotateKeyOnDemand",
      ]
      resources = ["*"]

      principals {
        type        = "AWS"
        identifiers = var.admin_principal_arns
      }
    }
  }

  dynamic "statement" {
    for_each = length(var.usage_principal_arns) > 0 ? [1] : []

    content {
      sid = "KeyUsers"
      actions = [
        "kms:Encrypt",
        "kms:Decrypt",
        "kms:ReEncrypt*",
        "kms:GenerateDataKey*",
        "kms:DescribeKey",
      ]
      resources = ["*"]

      principals {
        type        = "AWS"
        identifiers = var.usage_principal_arns
      }
    }
  }

  # Lets integrated services (EBS, RDS, ...) create grants on behalf of key users.
  dynamic "statement" {
    for_each = length(var.usage_principal_arns) > 0 ? [1] : []

    content {
      sid       = "KeyUsersGrantsForAwsResources"
      actions   = ["kms:CreateGrant", "kms:ListGrants", "kms:RevokeGrant"]
      resources = ["*"]

      principals {
        type        = "AWS"
        identifiers = var.usage_principal_arns
      }

      condition {
        test     = "Bool"
        variable = "kms:GrantIsForAWSResource"
        values   = ["true"]
      }
    }
  }

  dynamic "statement" {
    for_each = length(local.other_service_principals) > 0 ? [1] : []

    content {
      sid       = "AwsServices"
      actions   = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:DescribeKey"]
      resources = ["*"]

      principals {
        type        = "Service"
        identifiers = local.other_service_principals
      }

      # Confused-deputy protection: only on behalf of resources in this account.
      condition {
        test     = "StringEquals"
        variable = "aws:SourceAccount"
        values   = [local.account_id]
      }
    }
  }

  dynamic "statement" {
    for_each = local.use_logs ? [1] : []

    content {
      sid       = "CloudWatchLogs"
      actions   = ["kms:Encrypt*", "kms:Decrypt*", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:Describe*"]
      resources = ["*"]

      principals {
        type        = "Service"
        identifiers = [local.logs_principal]
      }

      condition {
        test     = "ArnLike"
        variable = "kms:EncryptionContext:aws:logs:arn"
        values   = ["arn:${local.partition}:logs:${local.region}:${local.account_id}:*"]
      }
    }
  }
}

# ---------------------------------------------------------------------------
# Key and aliases
# ---------------------------------------------------------------------------
resource "aws_kms_key" "this" {
  description             = coalesce(var.description, "${local.name_prefix} ${var.name} customer-managed key")
  key_usage               = "ENCRYPT_DECRYPT"
  enable_key_rotation     = var.enable_key_rotation
  rotation_period_in_days = var.enable_key_rotation ? var.rotation_period_in_days : null
  deletion_window_in_days = var.deletion_window_in_days
  multi_region            = var.multi_region
  policy                  = data.aws_iam_policy_document.key.json

  tags = {
    Name = "${local.name_prefix}-${var.name}"
  }
}

resource "aws_kms_alias" "this" {
  name          = local.alias_name
  target_key_id = aws_kms_key.this.key_id
}

resource "aws_kms_alias" "additional" {
  for_each = toset(var.additional_aliases)

  name          = "alias/${each.value}"
  target_key_id = aws_kms_key.this.key_id
}
