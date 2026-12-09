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
  description = "AWS region to deploy the Auto Scaling group into."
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
# Network (from foundation/vpc and foundation/security-groups)
# ---------------------------------------------------------------------------
variable "subnet_ids" {
  type        = list(string)
  description = "Private subnets the group launches instances in (one per AZ). From foundation/vpc: terraform output -json private_subnet_ids"

  validation {
    condition     = length(var.subnet_ids) > 0 && alltrue([for id in var.subnet_ids : can(regex("^subnet-[0-9a-f]+$", id))])
    error_message = "subnet_ids must contain at least one subnet ID (subnet-...)."
  }
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups attached to every instance. From foundation/security-groups: terraform output -raw app_security_group_id"

  validation {
    condition     = length(var.security_group_ids) > 0 && alltrue([for id in var.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))])
    error_message = "security_group_ids must contain at least one security group ID (sg-...)."
  }
}

variable "target_group_arns" {
  type        = list(string)
  description = "ALB/NLB target groups to register instances in; the group then uses ELB health checks. From networking/alb: terraform output -raw target_group_arn"
  default     = []

  validation {
    condition     = alltrue([for arn in var.target_group_arns : can(regex("^arn:aws[a-z-]*:elasticloadbalancing:.+:targetgroup/", arn))])
    error_message = "target_group_arns must contain target group ARNs."
  }
}

# ---------------------------------------------------------------------------
# Launch template
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Role of the instances, used in names: <project>-<env>-<name>."
  default     = "app"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "name must be 1-20 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "instance_type" {
  type        = string
  description = "Primary instance type. The AMI architecture follows it (t4g.* = arm64); every type in mixed_instance_types must have the same architecture."
  default     = "t3.micro"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*\\.[a-z0-9]+$", var.instance_type))
    error_message = "instance_type must look like an EC2 instance type, e.g. t3.micro."
  }
}

variable "os" {
  type        = string
  description = "Operating system of the AMI looked up from the public SSM parameters: ubuntu-24.04 or al2023. Ignored when ami_id is set."
  default     = "ubuntu-24.04"

  validation {
    condition     = contains(["ubuntu-24.04", "al2023"], var.os)
    error_message = "os must be ubuntu-24.04 or al2023."
  }
}

variable "ami_id" {
  type        = string
  description = "Pin a specific AMI ID (e.g. your golden image) instead of the latest one for os."
  default     = null

  validation {
    condition     = var.ami_id == null || can(regex("^ami-[0-9a-f]+$", var.ami_id))
    error_message = "ami_id must be an AMI ID (ami-...)."
  }
}

variable "root_volume_size" {
  type        = number
  description = "Root volume size in GiB (gp3, encrypted)."
  default     = 10

  validation {
    condition     = var.root_volume_size >= 8 && var.root_volume_size <= 16384
    error_message = "root_volume_size must be between 8 and 16384 GiB."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Optional customer-managed KMS key ARN for the root volumes. Null = the AWS-managed aws/ebs key. A CMK must allow the AWSServiceRoleForAutoScaling role."
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "iam_instance_profile_name" {
  type        = string
  description = "Existing instance profile, e.g. from foundation/iam (terraform output -raw ec2_instance_profile_name). Null = create a dedicated role + profile with SSM access."
  default     = null
}

variable "additional_policy_arns" {
  type        = list(string)
  description = "Extra managed policy ARNs attached to the role this folder creates (ignored when iam_instance_profile_name is set)."
  default     = []

  validation {
    condition     = alltrue([for arn in var.additional_policy_arns : can(regex("^arn:aws[a-z-]*:iam::", arn))])
    error_message = "additional_policy_arns must contain IAM policy ARNs."
  }
}

variable "enable_nginx_demo" {
  type        = bool
  description = "Install nginx with a page showing the instance ID through user data. Needs outbound internet (NAT Gateway) for the package download."
  default     = true
}

variable "user_data" {
  type        = string
  description = "Your own user data script (plain text). Overrides enable_nginx_demo when set."
  default     = null
}

variable "metadata_hop_limit" {
  type        = number
  description = "IMDSv2 PUT response hop limit. 1 blocks containers on the host from instance credentials; use 2 only if containers need IMDS."
  default     = 1

  validation {
    condition     = var.metadata_hop_limit >= 1 && var.metadata_hop_limit <= 64
    error_message = "metadata_hop_limit must be between 1 and 64."
  }
}

variable "enable_detailed_monitoring" {
  type        = bool
  description = "1-minute CloudWatch metrics instead of 5-minute (~$2.10/month per instance). Makes scaling react faster."
  default     = false
}

variable "cpu_credits" {
  type        = string
  description = "CPU credit mode for burstable (t*) instances. standard never bills extra; unlimited can add surplus-credit charges."
  default     = "standard"

  validation {
    condition     = contains(["standard", "unlimited"], var.cpu_credits)
    error_message = "cpu_credits must be standard or unlimited."
  }
}

# ---------------------------------------------------------------------------
# Capacity and scaling
# ---------------------------------------------------------------------------
variable "min_size" {
  type        = number
  description = "Minimum number of instances."
  default     = 1

  validation {
    condition     = var.min_size >= 0
    error_message = "min_size must be >= 0."
  }
}

variable "max_size" {
  type        = number
  description = "Maximum number of instances."
  default     = 3

  validation {
    condition     = var.max_size >= var.min_size && var.max_size >= 1
    error_message = "max_size must be >= 1 and >= min_size."
  }
}

variable "desired_capacity" {
  type        = number
  description = "Initial number of instances. Only used at creation: afterwards the scaling policy owns it."
  default     = 1

  validation {
    condition     = var.desired_capacity >= var.min_size && var.desired_capacity <= var.max_size
    error_message = "desired_capacity must be between min_size and max_size."
  }
}

variable "cpu_target_value" {
  type        = number
  description = "Target average CPU utilization (%) for the target tracking scaling policy."
  default     = 60

  validation {
    condition     = var.cpu_target_value > 0 && var.cpu_target_value < 100
    error_message = "cpu_target_value must be between 1 and 99."
  }
}

variable "health_check_grace_period" {
  type        = number
  description = "Seconds after launch before health checks count (time for user data to finish)."
  default     = 300

  validation {
    condition     = var.health_check_grace_period >= 0
    error_message = "health_check_grace_period must be >= 0."
  }
}

variable "instance_refresh_min_healthy_percentage" {
  type        = number
  description = "Share of capacity that must stay healthy while an instance refresh replaces instances after a launch template change."
  default     = 90

  validation {
    condition     = var.instance_refresh_min_healthy_percentage >= 0 && var.instance_refresh_min_healthy_percentage <= 100
    error_message = "instance_refresh_min_healthy_percentage must be between 0 and 100."
  }
}

# ---------------------------------------------------------------------------
# Mixed instances / Spot
# ---------------------------------------------------------------------------
variable "use_mixed_instances_policy" {
  type        = bool
  description = "Use a mixed instances policy (several instance types, optional Spot) instead of a single launch template."
  default     = false
}

variable "mixed_instance_types" {
  type        = list(string)
  description = "Extra instance types for the mixed instances policy (same architecture as instance_type). More types = better Spot availability."
  default     = ["t3a.micro", "t2.micro"]
}

variable "on_demand_base_capacity" {
  type        = number
  description = "Mixed policy: instances that are always On-Demand."
  default     = 0

  validation {
    condition     = var.on_demand_base_capacity >= 0
    error_message = "on_demand_base_capacity must be >= 0."
  }
}

variable "on_demand_percentage_above_base_capacity" {
  type        = number
  description = "Mixed policy: On-Demand share above the base. 100 = no Spot, 0 = all Spot (up to ~70-90% cheaper, can be interrupted)."
  default     = 100

  validation {
    condition     = var.on_demand_percentage_above_base_capacity >= 0 && var.on_demand_percentage_above_base_capacity <= 100
    error_message = "on_demand_percentage_above_base_capacity must be between 0 and 100."
  }
}

variable "spot_allocation_strategy" {
  type        = string
  description = "Mixed policy: how Spot capacity is chosen."
  default     = "price-capacity-optimized"

  validation {
    condition     = contains(["price-capacity-optimized", "capacity-optimized", "capacity-optimized-prioritized", "lowest-price"], var.spot_allocation_strategy)
    error_message = "spot_allocation_strategy must be price-capacity-optimized, capacity-optimized, capacity-optimized-prioritized or lowest-price."
  }
}
