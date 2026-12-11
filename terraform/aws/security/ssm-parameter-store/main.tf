data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"

  # Hierarchy /<project>/<env>/<key>; keys may contain slashes (e.g. "db/host").
  path_prefix = coalesce(var.path_prefix, "/${var.project}/${var.environment}")

  # Keys of a sensitive map are sensitive too; the names themselves are not secret.
  secure_keys = nonsensitive(toset(keys(var.secure_parameters)))

  parameter_path_arn = "arn:${data.aws_partition.current.partition}:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter${local.path_prefix}"
}

# ---------------------------------------------------------------------------
# Plain configuration: String and StringList
# ---------------------------------------------------------------------------
resource "aws_ssm_parameter" "plain" {
  #checkov:skip=CKV2_AWS_34:Non-secret configuration; secrets go to secure_parameters (SecureString, KMS-encrypted).
  for_each = var.parameters

  name            = "${local.path_prefix}/${each.key}"
  description     = each.value.description
  type            = each.value.type
  value           = each.value.type == "StringList" ? join(",", each.value.values) : each.value.value
  tier            = each.value.tier
  allowed_pattern = each.value.allowed_pattern
  data_type       = each.value.data_type

  tags = {
    Name = "${local.path_prefix}/${each.key}"
  }
}

# ---------------------------------------------------------------------------
# Secrets: SecureString encrypted with KMS
# ---------------------------------------------------------------------------
resource "aws_ssm_parameter" "secure" {
  for_each = local.secure_keys

  name        = "${local.path_prefix}/${each.key}"
  description = "Managed by Terraform (SecureString)."
  type        = "SecureString"
  value       = var.secure_parameters[each.key]
  key_id      = var.kms_key_arn # null = AWS-managed alias/aws/ssm
  tier        = var.secure_parameters_tier

  tags = {
    Name = "${local.path_prefix}/${each.key}"
  }
}

# ---------------------------------------------------------------------------
# Read-only policy for the whole hierarchy (attach to application roles)
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "read" {
  statement {
    sid = "ReadHierarchy"
    actions = [
      "ssm:GetParameter",
      "ssm:GetParameters",
      "ssm:GetParametersByPath",
    ]
    resources = [
      local.parameter_path_arn,
      "${local.parameter_path_arn}/*",
    ]
  }

  # DescribeParameters has no resource-level permissions.
  statement {
    sid       = "ListParameters"
    actions   = ["ssm:DescribeParameters"]
    resources = ["*"]
  }

  statement {
    sid       = "DecryptSecureStrings"
    actions   = ["kms:Decrypt"]
    resources = [var.kms_key_arn != null ? var.kms_key_arn : "arn:${data.aws_partition.current.partition}:kms:${var.region}:${data.aws_caller_identity.current.account_id}:key/*"]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${var.region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_policy" "read" {
  count = var.create_read_policy ? 1 : 0

  name        = "${local.name_prefix}-ssm-read"
  description = "Read SSM parameters under ${local.path_prefix}."
  policy      = data.aws_iam_policy_document.read.json
}
