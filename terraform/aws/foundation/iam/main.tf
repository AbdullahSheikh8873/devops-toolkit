data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

data "aws_region" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"
  partition   = data.aws_partition.current.partition
  account_id  = data.aws_caller_identity.current.account_id
  region      = data.aws_region.current.region

  # One attachment per (group, managed policy) pair.
  group_policy_attachments = merge([
    for group, cfg in var.groups : {
      for policy in cfg.managed_policy_names :
      "${group}:${policy}" => {
        group      = group
        policy_arn = "arn:${local.partition}:iam::aws:policy/${policy}"
      }
    }
  ]...)

  console_users = { for name, cfg in var.users : name => cfg if cfg.console_access }
}

# ---------------------------------------------------------------------------
# Account password policy (one per account)
# ---------------------------------------------------------------------------
resource "aws_iam_account_password_policy" "this" {
  #checkov:skip=CKV_AWS_9:Passwords expire after password_policy.max_password_age (90 days by default); checkov cannot resolve the object variable.
  count = var.manage_password_policy ? 1 : 0

  minimum_password_length        = var.password_policy.minimum_password_length
  require_lowercase_characters   = true
  require_uppercase_characters   = true
  require_numbers                = true
  require_symbols                = true
  allow_users_to_change_password = true
  max_password_age               = var.password_policy.max_password_age
  password_reuse_prevention      = var.password_policy.password_reuse_prevention
  hard_expiry                    = var.password_policy.hard_expiry
}

# ---------------------------------------------------------------------------
# Groups
# ---------------------------------------------------------------------------
resource "aws_iam_group" "this" {
  for_each = var.groups

  name = "${local.name_prefix}-${each.key}"
  path = each.value.path
}

resource "aws_iam_group_policy_attachment" "managed" {
  for_each = local.group_policy_attachments

  group      = aws_iam_group.this[each.value.group].name
  policy_arn = each.value.policy_arn
}

resource "aws_iam_group_policy_attachment" "enforce_mfa" {
  for_each = var.enforce_mfa ? var.groups : {}

  group      = aws_iam_group.this[each.key].name
  policy_arn = aws_iam_policy.enforce_mfa[0].arn
}

# ---------------------------------------------------------------------------
# Optional users (prefer IAM Identity Center for people)
# ---------------------------------------------------------------------------
resource "aws_iam_user" "this" {
  #checkov:skip=CKV_AWS_273:IAM users are optional (empty by default) for small accounts and labs; README recommends Identity Center.
  #checkov:skip=CKV2_AWS_22:Console access for optional users is the purpose of this resource; MFA is enforced through the enforce_mfa group policy.
  for_each = var.users

  name          = each.key
  path          = each.value.path
  force_destroy = var.users_force_destroy
}

resource "aws_iam_user_group_membership" "this" {
  for_each = var.users

  user   = aws_iam_user.this[each.key].name
  groups = [for group in each.value.groups : aws_iam_group.this[group].name]
}

resource "aws_iam_user_login_profile" "this" {
  for_each = local.console_users

  user                    = aws_iam_user.this[each.key].name
  pgp_key                 = var.pgp_key
  password_length         = 24
  password_reset_required = true

  # The provider cannot read these back; ignoring them avoids perpetual diffs/recreation.
  lifecycle {
    ignore_changes = [password_length, password_reset_required, pgp_key]
  }
}
