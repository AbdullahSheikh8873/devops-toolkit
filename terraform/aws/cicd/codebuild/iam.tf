# ---------------------------------------------------------------------------
# Service role
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }

    # Confused-deputy protection: only CodeBuild projects in this account.
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${local.project_name}-codebuild"
  description        = "Service role of the ${local.project_name} CodeBuild project."
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

data "aws_iam_policy_document" "this" {
  statement {
    sid       = "WriteBuildLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.this.arn}:*"]
  }

  # GetAuthorizationToken has no resource-level permissions.
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPushPull"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:DescribeImages",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = [local.ecr_repo_arn]
  }

  dynamic "statement" {
    for_each = var.enable_s3_cache ? [1] : []

    content {
      sid       = "S3Cache"
      actions   = ["s3:GetObject", "s3:PutObject", "s3:GetBucketAcl", "s3:GetBucketLocation"]
      resources = [aws_s3_bucket.cache[0].arn, "${aws_s3_bucket.cache[0].arn}/*"]
    }
  }

  dynamic "statement" {
    for_each = !local.is_pipeline_source && var.github_connection_arn != null ? [1] : []

    content {
      sid = "UseGitHubConnection"
      actions = [
        "codeconnections:UseConnection",
        "codeconnections:GetConnectionToken",
        "codestar-connections:UseConnection",
        "codestar-connections:GetConnectionToken",
      ]
      resources = [var.github_connection_arn]
    }
  }

  dynamic "statement" {
    for_each = length(var.parameter_store_variables) > 0 ? [1] : []

    content {
      sid     = "ReadBuildParameters"
      actions = ["ssm:GetParameters"]
      resources = [for name in values(var.parameter_store_variables) :
      "arn:${local.partition}:ssm:${var.region}:${local.account_id}:parameter/${trimprefix(name, "/")}"]
    }
  }

  dynamic "statement" {
    for_each = var.encryption_key_arn != null ? [1] : []

    content {
      sid       = "ArtifactKey"
      actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
      resources = [var.encryption_key_arn]
    }
  }

  # Builds inside a VPC: CodeBuild creates and deletes an ENI per build.
  dynamic "statement" {
    for_each = var.vpc_id != null ? [1] : []

    content {
      sid = "VpcNetworkInterfaces"
      actions = [
        "ec2:CreateNetworkInterface",
        "ec2:DeleteNetworkInterface",
        "ec2:DescribeDhcpOptions",
        "ec2:DescribeNetworkInterfaces",
        "ec2:DescribeSecurityGroups",
        "ec2:DescribeSubnets",
        "ec2:DescribeVpcs",
      ]
      resources = ["*"] # these EC2 actions do not support resource-level permissions
    }
  }

  dynamic "statement" {
    for_each = var.vpc_id != null ? [1] : []

    content {
      sid       = "VpcNetworkInterfacePermission"
      actions   = ["ec2:CreateNetworkInterfacePermission"]
      resources = ["arn:${local.partition}:ec2:${var.region}:${local.account_id}:network-interface/*"]

      condition {
        test     = "StringEquals"
        variable = "ec2:AuthorizedService"
        values   = ["codebuild.amazonaws.com"]
      }

      condition {
        test     = "ArnEquals"
        variable = "ec2:Subnet"
        values   = [for s in var.subnet_ids : "arn:${local.partition}:ec2:${var.region}:${local.account_id}:subnet/${s}"]
      }
    }
  }
}

resource "aws_iam_role_policy" "this" {
  name   = "build"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.this.json
}

resource "aws_iam_role_policy_attachment" "additional" {
  for_each = toset(var.additional_policy_arns)

  role       = aws_iam_role.this.name
  policy_arn = each.value
}
