data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  name_prefix   = "${var.project}-${var.environment}"
  pipeline_name = "${local.name_prefix}-${var.name}"
  account_id    = data.aws_caller_identity.current.account_id
  partition     = data.aws_partition.current.partition

  connection_arn = var.create_connection ? aws_codestarconnections_connection.github[0].arn : var.connection_arn

  codebuild_project_arn = "arn:${local.partition}:codebuild:${var.region}:${local.account_id}:project/${var.codebuild_project_name}"
}

# ---------------------------------------------------------------------------
# GitHub connection (must be approved once in the console: status PENDING -> AVAILABLE)
# ---------------------------------------------------------------------------
resource "aws_codestarconnections_connection" "github" {
  count = var.create_connection ? 1 : 0

  name          = substr("${local.name_prefix}-github", 0, 32)
  provider_type = "GitHub"
}

# ---------------------------------------------------------------------------
# Pipeline
# ---------------------------------------------------------------------------
resource "aws_codepipeline" "this" {
  #checkov:skip=CKV_AWS_219:Artifacts use the AWS-managed aws/s3 key by default; kms_key_arn switches to a customer-managed key.
  name           = local.pipeline_name
  pipeline_type  = "V2"
  execution_mode = var.execution_mode
  role_arn       = aws_iam_role.pipeline.arn

  artifact_store {
    type     = "S3"
    location = aws_s3_bucket.artifacts.bucket

    dynamic "encryption_key" {
      for_each = var.kms_key_arn != null ? [1] : []

      content {
        id   = var.kms_key_arn
        type = "KMS"
      }
    }
  }

  # V2 trigger: run on pushes to the branch (optionally only for some paths).
  trigger {
    provider_type = "CodeStarSourceConnection"

    git_configuration {
      source_action_name = "Source"

      push {
        branches {
          includes = [var.branch]
        }

        dynamic "file_paths" {
          for_each = length(var.trigger_file_paths) > 0 ? [1] : []

          content {
            includes = var.trigger_file_paths
          }
        }
      }
    }
  }

  stage {
    name = "Source"

    action {
      name             = "Source"
      category         = "Source"
      owner            = "AWS"
      provider         = "CodeStarSourceConnection"
      version          = "1"
      output_artifacts = ["source_output"]

      configuration = {
        ConnectionArn        = local.connection_arn
        FullRepositoryId     = "${var.github_owner}/${var.github_repository}"
        BranchName           = var.branch
        OutputArtifactFormat = "CODE_ZIP"
      }
    }
  }

  stage {
    name = "Build"

    action {
      name             = "Build"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      input_artifacts  = ["source_output"]
      output_artifacts = ["build_output"]

      configuration = {
        ProjectName = var.codebuild_project_name
      }
    }
  }

  dynamic "stage" {
    for_each = var.enable_manual_approval ? [1] : []

    content {
      name = "Approval"

      action {
        name     = "Approve"
        category = "Approval"
        owner    = "AWS"
        provider = "Manual"
        version  = "1"

        configuration = merge(
          { CustomData = "Approve deployment of ${var.github_owner}/${var.github_repository}@${var.branch} to ${var.environment}." },
          var.approval_sns_topic_arn != null ? { NotificationArn = var.approval_sns_topic_arn } : {},
        )
      }
    }
  }

  # ECS standard (rolling) deployment from imagedefinitions.json.
  dynamic "stage" {
    for_each = var.deploy_target == "ecs" ? [1] : []

    content {
      name = "Deploy"

      action {
        name            = "Deploy"
        category        = "Deploy"
        owner           = "AWS"
        provider        = "ECS"
        version         = "1"
        input_artifacts = ["build_output"]

        configuration = {
          ClusterName = var.ecs_cluster_name
          ServiceName = var.ecs_service_name
          FileName    = "imagedefinitions.json"
        }
      }
    }
  }

  # EC2 / Auto Scaling in-place deployment through CodeDeploy (appspec.yml in the artifact).
  dynamic "stage" {
    for_each = var.deploy_target == "codedeploy-ec2" ? [1] : []

    content {
      name = "Deploy"

      action {
        name            = "Deploy"
        category        = "Deploy"
        owner           = "AWS"
        provider        = "CodeDeploy"
        version         = "1"
        input_artifacts = ["build_output"]

        configuration = {
          ApplicationName     = var.codedeploy_application_name
          DeploymentGroupName = var.codedeploy_deployment_group_name
        }
      }
    }
  }

  # ECS blue/green through CodeDeploy (taskdef.json + appspec.yaml + imageDetail.json in the artifact).
  dynamic "stage" {
    for_each = var.deploy_target == "codedeploy-ecs" ? [1] : []

    content {
      name = "Deploy"

      action {
        name            = "Deploy"
        category        = "Deploy"
        owner           = "AWS"
        provider        = "CodeDeployToECS"
        version         = "1"
        input_artifacts = ["build_output"]

        configuration = {
          ApplicationName                = var.codedeploy_application_name
          DeploymentGroupName            = var.codedeploy_deployment_group_name
          TaskDefinitionTemplateArtifact = "build_output"
          TaskDefinitionTemplatePath     = "taskdef.json"
          AppSpecTemplateArtifact        = "build_output"
          AppSpecTemplatePath            = "appspec.yaml"
          Image1ArtifactName             = "build_output"
          Image1ContainerName            = "IMAGE1_NAME"
        }
      }
    }
  }

  tags = {
    Name = local.pipeline_name
  }

  depends_on = [aws_iam_role_policy.pipeline]
}
