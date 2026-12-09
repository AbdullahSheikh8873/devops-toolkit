# ---------------------------------------------------------------------------
# GitHub Actions OIDC: workflows exchange a short-lived GitHub token for AWS
# credentials. No access keys are stored in GitHub.
# ---------------------------------------------------------------------------
locals {
  github_repo_full = "${var.github_org}/${var.github_repo}"

  # Allowed `sub` claims: specific branches, environments and (optionally) pull requests.
  github_subjects = concat(
    [for branch in var.github_branches : "repo:${local.github_repo_full}:ref:refs/heads/${branch}"],
    [for env in var.github_environments : "repo:${local.github_repo_full}:environment:${env}"],
    var.github_allow_pull_requests ? ["repo:${local.github_repo_full}:pull_request"] : [],
  )

  github_oidc_provider_arn = var.enable_github_oidc ? (
    var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : var.github_oidc_provider_arn
  ) : null
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.enable_github_oidc && var.create_github_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # thumbprint_list is omitted: AWS validates GitHub's certificate through its own trusted CA library.
}

data "aws_iam_policy_document" "github_assume" {
  count = var.enable_github_oidc ? 1 : 0

  statement {
    sid     = "GitHubActionsAssumeRole"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.github_subjects
    }
  }
}

resource "aws_iam_role" "github_actions" {
  count = var.enable_github_oidc ? 1 : 0

  name                 = "${local.name_prefix}-github-actions"
  description          = "Assumed by GitHub Actions in ${local.github_repo_full} via OIDC."
  assume_role_policy   = data.aws_iam_policy_document.github_assume[0].json
  max_session_duration = var.github_role_max_session_duration
}

resource "aws_iam_role_policy_attachment" "github_actions" {
  for_each = var.enable_github_oidc ? { for i, arn in var.github_role_policy_arns : tostring(i) => arn } : {}

  role       = aws_iam_role.github_actions[0].name
  policy_arn = each.value
}
