locals {
  name_prefix  = "${var.project}-${var.environment}"
  secret_name  = "${local.name_prefix}/${var.name}"
  use_rotation = var.rotation_lambda_arn != null

  # JSON layout used by the AWS rotation templates for databases: username + password.
  secret_value = jsonencode(merge(var.extra_fields, {
    username = var.username
    password = random_password.this.result
  }))
}

resource "random_password" "this" {
  length           = var.password_length
  special          = var.password_special
  override_special = var.password_override_special
  min_lower        = 1
  min_upper        = 1
  min_numeric      = 1
}

# ---------------------------------------------------------------------------
# Secret
# ---------------------------------------------------------------------------
resource "aws_secretsmanager_secret" "this" {
  #checkov:skip=CKV2_AWS_57:Rotation needs a rotation Lambda for the target system; rotation_lambda_arn turns it on.
  #checkov:skip=CKV_AWS_149:Encrypted with the aws/secretsmanager key by default; kms_key_arn switches to a customer-managed key.
  name                    = local.secret_name
  description             = coalesce(var.description, "${local.name_prefix} ${var.name} credentials, managed by Terraform.")
  kms_key_id              = var.kms_key_arn
  recovery_window_in_days = var.recovery_window_in_days

  dynamic "replica" {
    for_each = toset(var.replica_regions)

    content {
      region = replica.value
    }
  }

  tags = {
    Name = local.secret_name
  }
}

# Without rotation Terraform owns the value: changing the password settings or
# extra_fields updates it.
resource "aws_secretsmanager_secret_version" "managed" {
  count = local.use_rotation ? 0 : 1

  secret_id     = aws_secretsmanager_secret.this.id
  secret_string = local.secret_value
}

# With rotation the Lambda owns the value after the first apply; Terraform only
# writes the initial version and then leaves it alone.
resource "aws_secretsmanager_secret_version" "rotated" {
  count = local.use_rotation ? 1 : 0

  secret_id     = aws_secretsmanager_secret.this.id
  secret_string = local.secret_value

  lifecycle {
    ignore_changes = [secret_string]
  }
}

# ---------------------------------------------------------------------------
# Optional rotation
# ---------------------------------------------------------------------------
resource "aws_lambda_permission" "rotation" {
  count = local.use_rotation ? 1 : 0

  statement_id  = "AllowSecretsManagerRotation-${replace(local.secret_name, "/", "-")}"
  action        = "lambda:InvokeFunction"
  function_name = var.rotation_lambda_arn
  principal     = "secretsmanager.amazonaws.com"
  source_arn    = aws_secretsmanager_secret.this.arn
}

resource "aws_secretsmanager_secret_rotation" "this" {
  #checkov:skip=CKV_AWS_304:rotation_days is validated to 1-90; checkov cannot resolve the conditional expression.
  count = local.use_rotation ? 1 : 0

  secret_id           = aws_secretsmanager_secret.this.id
  rotation_lambda_arn = var.rotation_lambda_arn
  rotate_immediately  = var.rotate_immediately

  rotation_rules {
    automatically_after_days = var.rotation_schedule_expression == null ? var.rotation_days : null
    schedule_expression      = var.rotation_schedule_expression
  }

  depends_on = [
    aws_lambda_permission.rotation,
    aws_secretsmanager_secret_version.rotated,
  ]
}

# ---------------------------------------------------------------------------
# Resource policy example: named readers only, nothing for other accounts
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "secret" {
  count = length(var.reader_principal_arns) > 0 ? 1 : 0

  statement {
    sid       = "AllowNamedReaders"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = ["*"] # "*" in a resource policy means this secret

    principals {
      type        = "AWS"
      identifiers = var.reader_principal_arns
    }
  }

  # Readers may not ask for an older value by staging label (e.g. AWSPREVIOUS after a rotation).
  statement {
    sid       = "DenyNonCurrentVersions"
    effect    = "Deny"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = var.reader_principal_arns
    }

    condition {
      test     = "ForAnyValue:StringNotEquals"
      variable = "secretsmanager:VersionStage"
      values   = ["AWSCURRENT"]
    }
  }
}

resource "aws_secretsmanager_secret_policy" "this" {
  count = length(var.reader_principal_arns) > 0 ? 1 : 0

  secret_arn = aws_secretsmanager_secret.this.arn
  policy     = data.aws_iam_policy_document.secret[0].json

  # Rejects any policy that would make the secret readable by a broad principal.
  block_public_policy = true
}

# ---------------------------------------------------------------------------
# Reader policy for applications (attach to an EC2/ECS/Lambda role)
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "read" {
  statement {
    sid       = "ReadThisSecret"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = [aws_secretsmanager_secret.this.arn]
  }

  dynamic "statement" {
    for_each = var.kms_key_arn == null ? [] : [1]

    content {
      sid       = "DecryptWithSecretKey"
      actions   = ["kms:Decrypt"]
      resources = [var.kms_key_arn]

      condition {
        test     = "StringEquals"
        variable = "kms:ViaService"
        values   = ["secretsmanager.${var.region}.amazonaws.com"]
      }
    }
  }
}

resource "aws_iam_policy" "read" {
  count = var.create_read_policy ? 1 : 0

  name        = "${local.name_prefix}-${replace(var.name, "/", "-")}-secret-read"
  description = "Read the ${local.secret_name} secret."
  policy      = data.aws_iam_policy_document.read.json
}
