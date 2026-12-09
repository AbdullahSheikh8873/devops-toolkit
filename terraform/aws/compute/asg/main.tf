data "aws_partition" "current" {}

# Provider default_tags do not reach instances launched by an Auto Scaling group: read them here
# and set them on the group (propagated to instances) and on the launch template (volumes, ENIs).
data "aws_default_tags" "current" {}

# The AMI architecture must match the instance type (t4g.* = arm64).
data "aws_ec2_instance_type" "this" {
  instance_type = var.instance_type
}

locals {
  name_prefix = "${var.project}-${var.environment}"
  name        = "${local.name_prefix}-${var.name}"

  architecture = contains(data.aws_ec2_instance_type.this.supported_architectures, "x86_64") ? "x86_64" : "arm64"

  ami_ssm_parameters = {
    "ubuntu-24.04" = "/aws/service/canonical/ubuntu/server/24.04/stable/current/${local.architecture == "arm64" ? "arm64" : "amd64"}/hvm/ebs-gp3/ami-id"
    "al2023"       = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-${local.architecture}"
  }

  ami_id = coalesce(var.ami_id, try(data.aws_ssm_parameter.ami[0].insecure_value, null))

  user_data = var.user_data != null ? var.user_data : (
    var.enable_nginx_demo ? templatefile("${path.module}/templates/user-data.sh.tftpl", { name = local.name }) : null
  )

  instance_tags = merge(data.aws_default_tags.current.tags, { Name = local.name })

  use_elb_health_check = length(var.target_group_arns) > 0
  mixed_instance_types = distinct(concat([var.instance_type], var.mixed_instance_types))
}

data "aws_ssm_parameter" "ami" {
  count = var.ami_id == null ? 1 : 0

  name = local.ami_ssm_parameters[var.os]
}

# Root device name differs per AMI (/dev/sda1 on Ubuntu, /dev/xvda on Amazon Linux).
data "aws_ami" "this" {
  filter {
    name   = "image-id"
    values = [local.ami_id]
  }
}

# ---------------------------------------------------------------------------
# Launch template
# ---------------------------------------------------------------------------
resource "aws_launch_template" "this" {
  name                   = "${local.name}-lt"
  description            = "Launch template for the ${local.name} Auto Scaling group."
  image_id               = local.ami_id
  instance_type          = var.instance_type
  vpc_security_group_ids = var.security_group_ids
  user_data              = local.user_data == null ? null : base64encode(local.user_data)
  update_default_version = true

  iam_instance_profile {
    name = local.instance_profile_name
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = var.metadata_hop_limit
    instance_metadata_tags      = "disabled"
  }

  block_device_mappings {
    device_name = data.aws_ami.this.root_device_name

    ebs {
      volume_type           = "gp3"
      volume_size           = var.root_volume_size
      encrypted             = true
      kms_key_id            = var.kms_key_arn
      delete_on_termination = true
    }
  }

  monitoring {
    enabled = var.enable_detailed_monitoring
  }

  dynamic "credit_specification" {
    for_each = startswith(var.instance_type, "t") ? [1] : []

    content {
      cpu_credits = var.cpu_credits
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags          = local.instance_tags
  }

  tag_specifications {
    resource_type = "network-interface"
    tags          = local.instance_tags
  }

  tags = {
    Name = "${local.name}-lt"
  }
}

# ---------------------------------------------------------------------------
# Auto Scaling group
# ---------------------------------------------------------------------------
resource "aws_autoscaling_group" "this" {
  name                      = "${local.name}-asg"
  vpc_zone_identifier       = var.subnet_ids
  min_size                  = var.min_size
  max_size                  = var.max_size
  desired_capacity          = var.desired_capacity
  target_group_arns         = var.target_group_arns
  health_check_type         = local.use_elb_health_check ? "ELB" : "EC2"
  health_check_grace_period = var.health_check_grace_period
  default_instance_warmup   = var.health_check_grace_period
  capacity_rebalance        = var.use_mixed_instances_policy && var.on_demand_percentage_above_base_capacity < 100
  termination_policies      = ["OldestLaunchTemplate", "Default"]

  enabled_metrics = [
    "GroupDesiredCapacity",
    "GroupInServiceInstances",
    "GroupMinSize",
    "GroupMaxSize",
    "GroupPendingInstances",
    "GroupTerminatingInstances",
  ]

  # Single instance type: plain launch template. An explicit version (not $Latest)
  # makes every template change update the group and start an instance refresh.
  dynamic "launch_template" {
    for_each = var.use_mixed_instances_policy ? [] : [1]

    content {
      id      = aws_launch_template.this.id
      version = aws_launch_template.this.latest_version
    }
  }

  dynamic "mixed_instances_policy" {
    for_each = var.use_mixed_instances_policy ? [1] : []

    content {
      instances_distribution {
        on_demand_base_capacity                  = var.on_demand_base_capacity
        on_demand_percentage_above_base_capacity = var.on_demand_percentage_above_base_capacity
        spot_allocation_strategy                 = var.spot_allocation_strategy
      }

      launch_template {
        launch_template_specification {
          launch_template_id = aws_launch_template.this.id
          version            = aws_launch_template.this.latest_version
        }

        dynamic "override" {
          for_each = local.mixed_instance_types

          content {
            instance_type = override.value
          }
        }
      }
    }
  }

  instance_refresh {
    strategy = "Rolling"

    preferences {
      min_healthy_percentage = var.instance_refresh_min_healthy_percentage
      skip_matching          = true
      auto_rollback          = true
    }
  }

  dynamic "tag" {
    for_each = local.instance_tags

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  lifecycle {
    # The scaling policy changes desired_capacity; Terraform must not reset it on every apply.
    ignore_changes = [desired_capacity]
  }
}

# ---------------------------------------------------------------------------
# Target tracking scaling on average CPU
# ---------------------------------------------------------------------------
resource "aws_autoscaling_policy" "cpu" {
  name                   = "${local.name}-cpu-target-tracking"
  autoscaling_group_name = aws_autoscaling_group.this.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    target_value = var.cpu_target_value

    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
  }
}
