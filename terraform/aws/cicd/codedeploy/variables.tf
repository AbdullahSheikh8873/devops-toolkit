# ---------------------------------------------------------------------------
# Standard variables (CONVENTIONS.md 2.4)
# ---------------------------------------------------------------------------
variable "project" {
  type        = string
  description = "Short project name, used as the prefix of every resource name."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.project))
    error_message = "project must be 2-21 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "environment" {
  type        = string
  description = "Deployment environment."
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "owner" {
  type        = string
  description = "Team or person responsible for these resources (used in tags)."
}

variable "region" {
  type        = string
  description = "AWS region of the instances / ECS service."
  default     = "us-east-1"

  validation {
    condition     = can(regex("^[a-z]{2}(-gov)?-[a-z]+-[0-9]$", var.region))
    error_message = "region must look like an AWS region code, e.g. us-east-1."
  }
}

variable "tags" {
  type        = map(string)
  description = "Extra tags merged into the default tags."
  default     = {}
}

# ---------------------------------------------------------------------------
# EC2 / Auto Scaling (in-place)
# ---------------------------------------------------------------------------
variable "ec2_deployment" {
  type = object({
    autoscaling_group_names = optional(list(string), [])
    ec2_tag_filters         = optional(map(string), {})
    deployment_config_name  = optional(string, "CodeDeployDefault.OneAtATime")
    target_group_name       = optional(string)
    instance_role_arns      = optional(list(string), [])
  })
  description = "In-place deployments to EC2. Targets: autoscaling_group_names (compute/asg) and/or instances matching all ec2_tag_filters (compute/ec2). target_group_name (networking/alb) takes each instance out of the load balancer while it updates. instance_role_arns: the instance roles of ASGs built from launch templates (CodeDeploy must pass them). Instances need the CodeDeploy agent. Null = no EC2 deployment group."
  default     = null

  validation {
    condition     = var.ec2_deployment == null || length(try(var.ec2_deployment.autoscaling_group_names, [])) + length(try(var.ec2_deployment.ec2_tag_filters, {})) > 0
    error_message = "ec2_deployment needs autoscaling_group_names or ec2_tag_filters."
  }

  validation {
    condition     = var.ec2_deployment == null || contains(["CodeDeployDefault.OneAtATime", "CodeDeployDefault.HalfAtATime", "CodeDeployDefault.AllAtOnce"], try(var.ec2_deployment.deployment_config_name, ""))
    error_message = "ec2_deployment.deployment_config_name must be CodeDeployDefault.OneAtATime, HalfAtATime or AllAtOnce (or create a custom config)."
  }
}

# ---------------------------------------------------------------------------
# ECS (blue/green)
# ---------------------------------------------------------------------------
variable "ecs_deployment" {
  type = object({
    cluster_name             = string
    service_name             = string
    prod_listener_arn        = string
    test_listener_arn        = optional(string)
    blue_target_group_name   = string
    green_target_group_name  = string
    deployment_config_name   = optional(string, "CodeDeployDefault.ECSAllAtOnce")
    ready_wait_minutes       = optional(number, 0)
    termination_wait_minutes = optional(number, 5)
  })
  description = "Blue/green deployments of an ECS service. The service must use deployment_controller type CODE_DEPLOY and start on the blue target group; both target groups belong to the ALB of prod_listener_arn. ready_wait_minutes > 0 stops before shifting traffic until someone continues the deployment. Null = no ECS deployment group."
  default     = null

  validation {
    condition     = var.ecs_deployment == null || can(regex("^arn:aws[a-z-]*:elasticloadbalancing:", try(var.ecs_deployment.prod_listener_arn, "")))
    error_message = "ecs_deployment.prod_listener_arn must be an ELB listener ARN."
  }

  validation {
    condition = var.ecs_deployment == null || contains([
      "CodeDeployDefault.ECSAllAtOnce",
      "CodeDeployDefault.ECSLinear10PercentEvery1Minutes",
      "CodeDeployDefault.ECSLinear10PercentEvery3Minutes",
      "CodeDeployDefault.ECSCanary10Percent5Minutes",
      "CodeDeployDefault.ECSCanary10Percent15Minutes",
    ], try(var.ecs_deployment.deployment_config_name, ""))
    error_message = "ecs_deployment.deployment_config_name must be one of the CodeDeployDefault.ECS* configurations."
  }

  validation {
    condition     = var.ecs_deployment == null || (try(var.ecs_deployment.ready_wait_minutes, 0) >= 0 && try(var.ecs_deployment.ready_wait_minutes, 0) <= 2880 && try(var.ecs_deployment.termination_wait_minutes, 0) >= 0 && try(var.ecs_deployment.termination_wait_minutes, 0) <= 2880)
    error_message = "ready_wait_minutes and termination_wait_minutes must be between 0 and 2880."
  }
}

# ---------------------------------------------------------------------------
# Safety and notifications
# ---------------------------------------------------------------------------
variable "alarm_names" {
  type        = list(string)
  description = "CloudWatch alarms that stop and roll back a deployment when they fire (up to 10), e.g. ALB 5xx from monitoring/cloudwatch: terraform output -json alarm_names."
  default     = []

  validation {
    condition     = length(var.alarm_names) <= 10
    error_message = "CodeDeploy accepts at most 10 alarms per deployment group."
  }
}

variable "notification_topic_arn" {
  type        = string
  description = "SNS topic for deployment start/success/failure/rollback events (messaging/sns: terraform output -raw topic_arn). Null = no notifications."
  default     = null

  validation {
    condition     = var.notification_topic_arn == null || can(regex("^arn:aws[a-z-]*:sns:", var.notification_topic_arn))
    error_message = "notification_topic_arn must be an SNS topic ARN."
  }
}
