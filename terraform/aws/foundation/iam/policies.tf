# ---------------------------------------------------------------------------
# MFA enforcement: users can only manage their own password/MFA until they
# sign in with MFA. Based on the AWS documented "self-manage MFA" policy.
# `&{aws:username}` is the policy variable, escaped for Terraform.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "enforce_mfa" {
  statement {
    sid       = "AllowViewAccountInfo"
    actions   = ["iam:GetAccountPasswordPolicy", "iam:ListVirtualMFADevices"]
    resources = ["*"]
  }

  statement {
    sid       = "AllowManageOwnPasswordAndUser"
    actions   = ["iam:ChangePassword", "iam:GetUser", "iam:GetLoginProfile"]
    resources = ["arn:${local.partition}:iam::${local.account_id}:user/&{aws:username}"]
  }

  statement {
    sid = "AllowManageOwnAccessKeys"
    actions = [
      "iam:CreateAccessKey",
      "iam:DeleteAccessKey",
      "iam:GetAccessKeyLastUsed",
      "iam:ListAccessKeys",
      "iam:UpdateAccessKey",
    ]
    resources = ["arn:${local.partition}:iam::${local.account_id}:user/&{aws:username}"]
  }

  statement {
    sid       = "AllowCreateOwnVirtualMFADevice"
    actions   = ["iam:CreateVirtualMFADevice"]
    resources = ["arn:${local.partition}:iam::${local.account_id}:mfa/*"]
  }

  statement {
    sid = "AllowManageOwnUserMFA"
    actions = [
      "iam:DeactivateMFADevice",
      "iam:EnableMFADevice",
      "iam:GetMFADevice",
      "iam:ListMFADevices",
      "iam:ResyncMFADevice",
    ]
    resources = ["arn:${local.partition}:iam::${local.account_id}:user/&{aws:username}"]
  }

  statement {
    sid    = "DenyAllExceptListedIfNoMFA"
    effect = "Deny"
    not_actions = [
      "iam:ChangePassword",
      "iam:CreateVirtualMFADevice",
      "iam:EnableMFADevice",
      "iam:GetAccountPasswordPolicy",
      "iam:GetLoginProfile",
      "iam:GetMFADevice",
      "iam:GetUser",
      "iam:ListMFADevices",
      "iam:ListVirtualMFADevices",
      "iam:ResyncMFADevice",
      "sts:GetSessionToken",
    ]
    resources = ["*"]

    condition {
      test     = "BoolIfExists"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["false"]
    }
  }
}

resource "aws_iam_policy" "enforce_mfa" {
  count = var.enforce_mfa ? 1 : 0

  name        = "${local.name_prefix}-enforce-mfa"
  description = "Deny everything except self-service password/MFA management until the user authenticates with MFA."
  policy      = data.aws_iam_policy_document.enforce_mfa.json
}

# ---------------------------------------------------------------------------
# Example customer-managed least-privilege policy for an application:
#   - list + read objects under ONE prefix of ONE bucket
#   - read SSM parameters under /<project>/<environment>/
#   - decrypt SecureString parameters only through SSM in this region
# ---------------------------------------------------------------------------
locals {
  example_bucket_name = coalesce(var.example_app_bucket_name, "${local.name_prefix}-app-data")
  example_bucket_arn  = "arn:${local.partition}:s3:::${local.example_bucket_name}"
  example_param_path  = "arn:${local.partition}:ssm:${local.region}:${local.account_id}:parameter/${var.project}/${var.environment}"
}

data "aws_iam_policy_document" "example_app" {
  statement {
    sid       = "ListOwnPrefix"
    actions   = ["s3:ListBucket"]
    resources = [local.example_bucket_arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["${var.example_app_bucket_prefix}*"]
    }
  }

  statement {
    sid       = "ReadOwnPrefix"
    actions   = ["s3:GetObject", "s3:GetObjectVersion"]
    resources = ["${local.example_bucket_arn}/${var.example_app_bucket_prefix}*"]
  }

  statement {
    sid       = "ReadOwnParameters"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
    resources = [local.example_param_path, "${local.example_param_path}/*"]
  }

  statement {
    sid       = "DecryptParametersViaSsmOnly"
    actions   = ["kms:Decrypt"]
    resources = ["arn:${local.partition}:kms:${local.region}:${local.account_id}:key/*"]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${local.region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_policy" "example_app" {
  count = var.create_example_app_policy ? 1 : 0

  name        = "${local.name_prefix}-example-app-read"
  description = "Example least-privilege policy: read s3://${local.example_bucket_name}/${var.example_app_bucket_prefix} and SSM /${var.project}/${var.environment}/*."
  policy      = data.aws_iam_policy_document.example_app.json
}
