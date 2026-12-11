data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"
  partition   = data.aws_partition.current.partition

  ec2 = var.ec2_deployment

  # try(): HCL does not short-circuit, so attributes of a null object need a fallback.
  ec2_instance_role_arns = try(var.ec2_deployment.instance_role_arns, [])
  ecs                    = var.ecs_deployment

  auto_rollback_events = length(var.alarm_names) > 0 ? ["DEPLOYMENT_FAILURE", "DEPLOYMENT_STOP_ON_ALARM"] : ["DEPLOYMENT_FAILURE"]
}

# ---------------------------------------------------------------------------
# Service role
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["codedeploy.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${local.name_prefix}-codedeploy"
  description        = "CodeDeploy service role for ${local.name_prefix}."
  assume_role_policy = data.aws_iam_policy_document.assume.json

  lifecycle {
    precondition {
      condition     = var.ec2_deployment != null || var.ecs_deployment != null
      error_message = "Set ec2_deployment, ecs_deployment or both."
    }
  }
}

resource "aws_iam_role_policy_attachment" "ec2" {
  count = local.ec2 != null ? 1 : 0

  role       = aws_iam_role.this.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AWSCodeDeployRole"
}

resource "aws_iam_role_policy_attachment" "ecs" {
  count = local.ecs != null ? 1 : 0

  role       = aws_iam_role.this.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AWSCodeDeployRoleForECS"
}

# ASGs built from launch templates: CodeDeploy launches replacement instances
# with the template, so it must pass the instance role to EC2.
data "aws_iam_policy_document" "asg_launch_template" {
  count = length(local.ec2_instance_role_arns) > 0 ? 1 : 0

  statement {
    sid       = "PassInstanceRole"
    actions   = ["iam:PassRole"]
    resources = local.ec2_instance_role_arns

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }

  # Instance, volume and ENI IDs are unknown before launch: scope to this account
  # and region, plus public/shared AMIs and snapshots (they have no account in the ARN).
  statement {
    sid     = "LaunchWithTemplate"
    actions = ["ec2:RunInstances"]
    resources = [
      "arn:${local.partition}:ec2:${var.region}:${data.aws_caller_identity.current.account_id}:*",
      "arn:${local.partition}:ec2:${var.region}::image/*",
      "arn:${local.partition}:ec2:${var.region}::snapshot/*",
    ]
  }

  statement {
    sid       = "TagOnLaunchOnly"
    actions   = ["ec2:CreateTags"]
    resources = ["arn:${local.partition}:ec2:${var.region}:${data.aws_caller_identity.current.account_id}:*/*"]

    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values   = ["RunInstances"]
    }
  }
}

resource "aws_iam_role_policy" "asg_launch_template" {
  count = length(local.ec2_instance_role_arns) > 0 ? 1 : 0

  name   = "asg-launch-template"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.asg_launch_template[0].json
}

# ---------------------------------------------------------------------------
# EC2 / Auto Scaling: in-place deployments
# ---------------------------------------------------------------------------
resource "aws_codedeploy_app" "ec2" {
  count = local.ec2 != null ? 1 : 0

  name             = "${local.name_prefix}-ec2"
  compute_platform = "Server"
}

resource "aws_codedeploy_deployment_group" "ec2" {
  count = local.ec2 != null ? 1 : 0

  app_name               = aws_codedeploy_app.ec2[0].name
  deployment_group_name  = "${local.name_prefix}-ec2-in-place"
  service_role_arn       = aws_iam_role.this.arn
  deployment_config_name = local.ec2.deployment_config_name
  autoscaling_groups     = local.ec2.autoscaling_group_names

  # Instances that do not belong to an ASG, selected by tags.
  dynamic "ec2_tag_set" {
    for_each = length(local.ec2.ec2_tag_filters) > 0 ? [1] : []

    content {
      dynamic "ec2_tag_filter" {
        for_each = local.ec2.ec2_tag_filters

        content {
          key   = ec2_tag_filter.key
          value = ec2_tag_filter.value
          type  = "KEY_AND_VALUE"
        }
      }
    }
  }

  deployment_style {
    deployment_type   = "IN_PLACE"
    deployment_option = local.ec2.target_group_name != null ? "WITH_TRAFFIC_CONTROL" : "WITHOUT_TRAFFIC_CONTROL"
  }

  # Deregisters each instance from the target group while it is updated.
  dynamic "load_balancer_info" {
    for_each = local.ec2.target_group_name != null ? [1] : []

    content {
      target_group_info {
        name = local.ec2.target_group_name
      }
    }
  }

  auto_rollback_configuration {
    enabled = true
    events  = local.auto_rollback_events
  }

  dynamic "alarm_configuration" {
    for_each = length(var.alarm_names) > 0 ? [1] : []

    content {
      enabled = true
      alarms  = var.alarm_names
    }
  }

  dynamic "trigger_configuration" {
    for_each = var.notification_topic_arn != null ? [1] : []

    content {
      trigger_name       = "${local.name_prefix}-ec2-deployments"
      trigger_target_arn = var.notification_topic_arn
      trigger_events     = ["DeploymentStart", "DeploymentSuccess", "DeploymentFailure", "DeploymentRollback"]
    }
  }

  # New instances launched by the ASG during a deployment get the last good revision.
  outdated_instances_strategy = "UPDATE"
}

# ---------------------------------------------------------------------------
# ECS: blue/green deployments behind an ALB
# ---------------------------------------------------------------------------
resource "aws_codedeploy_app" "ecs" {
  count = local.ecs != null ? 1 : 0

  name             = "${local.name_prefix}-ecs"
  compute_platform = "ECS"
}

resource "aws_codedeploy_deployment_group" "ecs" {
  count = local.ecs != null ? 1 : 0

  app_name               = aws_codedeploy_app.ecs[0].name
  deployment_group_name  = "${local.name_prefix}-ecs-blue-green"
  service_role_arn       = aws_iam_role.this.arn
  deployment_config_name = local.ecs.deployment_config_name

  deployment_style {
    deployment_type   = "BLUE_GREEN"
    deployment_option = "WITH_TRAFFIC_CONTROL"
  }

  ecs_service {
    cluster_name = local.ecs.cluster_name
    service_name = local.ecs.service_name
  }

  load_balancer_info {
    target_group_pair_info {
      prod_traffic_route {
        listener_arns = [local.ecs.prod_listener_arn]
      }

      dynamic "test_traffic_route" {
        for_each = local.ecs.test_listener_arn != null ? [1] : []

        content {
          listener_arns = [local.ecs.test_listener_arn]
        }
      }

      target_group {
        name = local.ecs.blue_target_group_name
      }

      target_group {
        name = local.ecs.green_target_group_name
      }
    }
  }

  blue_green_deployment_config {
    deployment_ready_option {
      # 0 = shift traffic as soon as the green tasks are healthy; >0 waits for a manual "continue".
      action_on_timeout    = local.ecs.ready_wait_minutes == 0 ? "CONTINUE_DEPLOYMENT" : "STOP_DEPLOYMENT"
      wait_time_in_minutes = local.ecs.ready_wait_minutes == 0 ? null : local.ecs.ready_wait_minutes
    }

    terminate_blue_instances_on_deployment_success {
      action                           = "TERMINATE"
      termination_wait_time_in_minutes = local.ecs.termination_wait_minutes
    }
  }

  auto_rollback_configuration {
    enabled = true
    events  = local.auto_rollback_events
  }

  dynamic "alarm_configuration" {
    for_each = length(var.alarm_names) > 0 ? [1] : []

    content {
      enabled = true
      alarms  = var.alarm_names
    }
  }

  dynamic "trigger_configuration" {
    for_each = var.notification_topic_arn != null ? [1] : []

    content {
      trigger_name       = "${local.name_prefix}-ecs-deployments"
      trigger_target_arn = var.notification_topic_arn
      trigger_events     = ["DeploymentStart", "DeploymentSuccess", "DeploymentFailure", "DeploymentRollback"]
    }
  }

  depends_on = [aws_iam_role_policy_attachment.ecs]
}
