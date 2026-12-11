locals {
  uses_codedeploy = contains(["codedeploy-ec2", "codedeploy-ecs"], var.deploy_target)
  uses_ecs        = contains(["ecs", "codedeploy-ecs"], var.deploy_target)

  codedeploy_app_arn   = "arn:${local.partition}:codedeploy:${var.region}:${local.account_id}:application:${coalesce(var.codedeploy_application_name, "-")}"
  codedeploy_group_arn = "arn:${local.partition}:codedeploy:${var.region}:${local.account_id}:deploymentgroup:${coalesce(var.codedeploy_application_name, "-")}/${coalesce(var.codedeploy_deployment_group_name, "-")}"
  ecs_service_arn      = "arn:${local.partition}:ecs:${var.region}:${local.account_id}:service/${coalesce(var.ecs_cluster_name, "-")}/${coalesce(var.ecs_service_name, "-")}"
}

# ---------------------------------------------------------------------------
# Pipeline role
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "pipeline_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["codepipeline.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "pipeline" {
  name               = "${local.pipeline_name}-codepipeline"
  description        = "Service role of the ${local.pipeline_name} pipeline."
  assume_role_policy = data.aws_iam_policy_document.pipeline_assume.json
}

data "aws_iam_policy_document" "pipeline" {
  statement {
    sid = "Artifacts"
    actions = [
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:PutObject",
      "s3:GetBucketVersioning",
      "s3:GetBucketLocation",
      "s3:ListBucket",
    ]
    resources = [aws_s3_bucket.artifacts.arn, "${aws_s3_bucket.artifacts.arn}/*"]
  }

  statement {
    sid = "UseGitHubConnection"
    actions = [
      "codestar-connections:UseConnection",
      "codeconnections:UseConnection",
    ]
    resources = [local.connection_arn]
  }

  statement {
    sid       = "RunBuild"
    actions   = ["codebuild:StartBuild", "codebuild:BatchGetBuilds"]
    resources = [local.codebuild_project_arn]
  }

  dynamic "statement" {
    for_each = var.kms_key_arn != null ? [1] : []

    content {
      sid       = "ArtifactKey"
      actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
      resources = [var.kms_key_arn]
    }
  }

  dynamic "statement" {
    for_each = var.enable_manual_approval && var.approval_sns_topic_arn != null ? [1] : []

    content {
      sid       = "NotifyApprovers"
      actions   = ["sns:Publish"]
      resources = [var.approval_sns_topic_arn]
    }
  }

  dynamic "statement" {
    for_each = local.uses_codedeploy ? [1] : []

    content {
      sid       = "CodeDeployApplication"
      actions   = ["codedeploy:GetApplication", "codedeploy:GetApplicationRevision", "codedeploy:RegisterApplicationRevision"]
      resources = [local.codedeploy_app_arn]
    }
  }

  dynamic "statement" {
    for_each = local.uses_codedeploy ? [1] : []

    content {
      sid       = "CodeDeployDeployment"
      actions   = ["codedeploy:CreateDeployment", "codedeploy:GetDeployment"]
      resources = [local.codedeploy_group_arn]
    }
  }

  dynamic "statement" {
    for_each = local.uses_codedeploy ? [1] : []

    content {
      sid       = "CodeDeployConfig"
      actions   = ["codedeploy:GetDeploymentConfig"]
      resources = ["arn:${local.partition}:codedeploy:${var.region}:${local.account_id}:deploymentconfig:*"]
    }
  }

  dynamic "statement" {
    for_each = var.deploy_target == "ecs" ? [1] : []

    content {
      sid       = "UpdateEcsService"
      actions   = ["ecs:DescribeServices", "ecs:UpdateService"]
      resources = [local.ecs_service_arn]
    }
  }

  # Task definitions have no ARN before they are registered.
  dynamic "statement" {
    for_each = local.uses_ecs ? [1] : []

    content {
      sid       = "RegisterTaskDefinitions"
      actions   = ["ecs:RegisterTaskDefinition", "ecs:DescribeTaskDefinition", "ecs:TagResource"]
      resources = ["arn:${local.partition}:ecs:${var.region}:${local.account_id}:task-definition/*"]
    }
  }

  dynamic "statement" {
    for_each = local.uses_ecs ? [1] : []

    content {
      sid       = "PassTaskRoles"
      actions   = ["iam:PassRole"]
      resources = var.ecs_pass_role_arns

      condition {
        test     = "StringEquals"
        variable = "iam:PassedToService"
        values   = ["ecs-tasks.amazonaws.com"]
      }
    }
  }
}

resource "aws_iam_role_policy" "pipeline" {
  name   = "pipeline"
  role   = aws_iam_role.pipeline.id
  policy = data.aws_iam_policy_document.pipeline.json
}

# ---------------------------------------------------------------------------
# Let the CodeBuild role (cicd/codebuild) use this pipeline's artifact bucket
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "codebuild_artifacts" {
  statement {
    sid       = "PipelineArtifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject"]
    resources = ["${aws_s3_bucket.artifacts.arn}/*"]
  }

  statement {
    sid       = "PipelineArtifactBucket"
    actions   = ["s3:GetBucketAcl", "s3:GetBucketLocation"]
    resources = [aws_s3_bucket.artifacts.arn]
  }

  dynamic "statement" {
    for_each = var.kms_key_arn != null ? [1] : []

    content {
      sid       = "PipelineArtifactKey"
      actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
      resources = [var.kms_key_arn]
    }
  }
}

resource "aws_iam_role_policy" "codebuild_artifacts" {
  count = var.codebuild_service_role_name != null ? 1 : 0

  name   = "${local.pipeline_name}-artifacts"
  role   = var.codebuild_service_role_name
  policy = data.aws_iam_policy_document.codebuild_artifacts.json
}
