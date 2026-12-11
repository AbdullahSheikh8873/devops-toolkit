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
  description = "AWS region to deploy the ECS cluster into."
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
  description = "Subnets for the tasks: private subnets (need a NAT Gateway or VPC endpoints to pull images), or public subnets with assign_public_ip = true. From foundation/vpc: terraform output -json private_subnet_ids"

  validation {
    condition     = length(var.subnet_ids) > 0 && alltrue([for id in var.subnet_ids : can(regex("^subnet-[0-9a-f]+$", id))])
    error_message = "subnet_ids must contain at least one subnet ID (subnet-...)."
  }
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups for the task ENIs. From foundation/security-groups: terraform output -raw app_security_group_id"

  validation {
    condition     = length(var.security_group_ids) > 0 && alltrue([for id in var.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))])
    error_message = "security_group_ids must contain at least one security group ID (sg-...)."
  }
}

variable "assign_public_ip" {
  type        = bool
  description = "Give tasks a public IP. Only for public subnets without a NAT Gateway (lab setups): the security group still controls inbound access."
  default     = false
}

# ---------------------------------------------------------------------------
# Cluster
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Service name, used in resource names: <project>-<env>-<name>."
  default     = "web"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "name must be 1-20 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "enable_container_insights" {
  type        = bool
  description = "CloudWatch Container Insights for the cluster (custom metrics billed per task, roughly $1-3/month per task)."
  default     = false
}

variable "capacity_provider_strategy" {
  type = list(object({
    capacity_provider = string
    weight            = number
    base              = optional(number, 0)
  }))
  description = "How tasks are spread over FARGATE and FARGATE_SPOT (up to ~70% cheaper, can be interrupted). Default: all On-Demand Fargate."
  default = [
    { capacity_provider = "FARGATE", weight = 1, base = 1 },
  ]

  validation {
    condition     = length(var.capacity_provider_strategy) > 0 && alltrue([for s in var.capacity_provider_strategy : contains(["FARGATE", "FARGATE_SPOT"], s.capacity_provider)])
    error_message = "capacity_provider_strategy needs at least one entry, each FARGATE or FARGATE_SPOT."
  }
}

# ---------------------------------------------------------------------------
# Task definition
# ---------------------------------------------------------------------------
variable "container_image" {
  type        = string
  description = "Container image. Default: nginx from ECR Public (no Docker Hub rate limits). For your ECR repo: <account>.dkr.ecr.<region>.amazonaws.com/<repo>:<tag>."
  default     = "public.ecr.aws/nginx/nginx:stable-alpine"
}

variable "container_port" {
  type        = number
  description = "Port the container listens on (also the target group port)."
  default     = 80

  validation {
    condition     = var.container_port >= 1 && var.container_port <= 65535
    error_message = "container_port must be between 1 and 65535."
  }
}

variable "task_cpu" {
  type        = number
  description = "Task CPU units (256 = 0.25 vCPU). Must be a valid Fargate CPU/memory pair."
  default     = 256

  validation {
    condition     = contains([256, 512, 1024, 2048, 4096, 8192, 16384], var.task_cpu)
    error_message = "task_cpu must be 256, 512, 1024, 2048, 4096, 8192 or 16384."
  }
}

variable "task_memory" {
  type        = number
  description = "Task memory in MiB. 256 CPU allows 512, 1024 or 2048."
  default     = 512

  validation {
    condition     = var.task_memory >= 512 && var.task_memory <= 122880
    error_message = "task_memory must be between 512 and 122880 MiB."
  }
}

variable "cpu_architecture" {
  type        = string
  description = "Task CPU architecture. ARM64 (Graviton) is ~20% cheaper; the image must support it (the default nginx image does)."
  default     = "X86_64"

  validation {
    condition     = contains(["X86_64", "ARM64"], var.cpu_architecture)
    error_message = "cpu_architecture must be X86_64 or ARM64."
  }
}

variable "container_environment" {
  type        = map(string)
  description = "Plain environment variables for the container. Use container_secrets for anything sensitive."
  default     = {}
}

variable "container_secrets" {
  type        = map(string)
  description = "Secrets injected as environment variables: name => Secrets Manager secret ARN or SSM parameter ARN. The execution role gets read access to exactly these."
  default     = {}

  validation {
    condition     = alltrue([for arn in values(var.container_secrets) : can(regex("^arn:aws[a-z-]*:(secretsmanager|ssm):", arn))])
    error_message = "container_secrets values must be Secrets Manager secret or SSM parameter ARNs."
  }
}

variable "readonly_root_filesystem" {
  type        = bool
  description = "Mount the container root filesystem read-only. The default nginx image writes to /var/cache and /var/run, so it is off; turn it on for images built for it."
  default     = false
}

variable "task_role_policy_arns" {
  type        = list(string)
  description = "Managed policy ARNs for the task role (what the application may call)."
  default     = []

  validation {
    condition     = alltrue([for arn in var.task_role_policy_arns : can(regex("^arn:aws[a-z-]*:iam::", arn))])
    error_message = "task_role_policy_arns must contain IAM policy ARNs."
  }
}

variable "log_retention_days" {
  type        = number
  description = "CloudWatch Logs retention for container logs, in days."
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a value CloudWatch Logs accepts (1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, ...)."
  }
}

variable "log_kms_key_arn" {
  type        = string
  description = "Optional KMS key ARN for the log group. The key policy must allow the logs.<region>.amazonaws.com service."
  default     = null

  validation {
    condition     = var.log_kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.log_kms_key_arn))
    error_message = "log_kms_key_arn must be a KMS key ARN."
  }
}

# ---------------------------------------------------------------------------
# Service
# ---------------------------------------------------------------------------
variable "desired_count" {
  type        = number
  description = "Initial number of tasks. Only used at creation when auto scaling is on: afterwards the scaling policy owns it."
  default     = 1

  validation {
    condition     = var.desired_count >= 0
    error_message = "desired_count must be >= 0."
  }
}

variable "target_group_arn" {
  type        = string
  description = "ALB target group (target_type = ip) to register tasks in. Null = no load balancer. From networking/alb: terraform output -raw target_group_arn"
  default     = null

  validation {
    condition     = var.target_group_arn == null || can(regex("^arn:aws[a-z-]*:elasticloadbalancing:.+:targetgroup/", var.target_group_arn))
    error_message = "target_group_arn must be a target group ARN."
  }
}

variable "health_check_grace_period_seconds" {
  type        = number
  description = "Seconds the service ignores failing load balancer health checks after a task starts (only with target_group_arn)."
  default     = 60

  validation {
    condition     = var.health_check_grace_period_seconds >= 0 && var.health_check_grace_period_seconds <= 2147483647
    error_message = "health_check_grace_period_seconds must be >= 0."
  }
}

variable "deployment_controller" {
  type        = string
  description = "ECS = rolling updates by ECS (Terraform or CodePipeline's ECS action roll out new task definitions). CODE_DEPLOY = blue/green through cicd/codedeploy: needs target_group_arn (the blue group), and CodeDeploy then owns the task definition and active target group. Changing it replaces the service."
  default     = "ECS"

  validation {
    condition     = contains(["ECS", "CODE_DEPLOY"], var.deployment_controller)
    error_message = "deployment_controller must be ECS or CODE_DEPLOY."
  }

  validation {
    condition     = var.deployment_controller == "ECS" || var.target_group_arn != null
    error_message = "deployment_controller = CODE_DEPLOY needs target_group_arn (the blue target group)."
  }
}

variable "enable_execute_command" {
  type        = bool
  description = "Allow `aws ecs execute-command` (shell into running containers through SSM). Needs outbound access to SSM."
  default     = false
}

# ---------------------------------------------------------------------------
# Service auto scaling
# ---------------------------------------------------------------------------
variable "enable_autoscaling" {
  type        = bool
  description = "Target tracking auto scaling of the task count on average CPU."
  default     = true
}

variable "autoscaling_min_capacity" {
  type        = number
  description = "Minimum number of tasks."
  default     = 1

  validation {
    condition     = var.autoscaling_min_capacity >= 0
    error_message = "autoscaling_min_capacity must be >= 0."
  }
}

variable "autoscaling_max_capacity" {
  type        = number
  description = "Maximum number of tasks."
  default     = 3

  validation {
    condition     = var.autoscaling_max_capacity >= var.autoscaling_min_capacity
    error_message = "autoscaling_max_capacity must be >= autoscaling_min_capacity."
  }
}

variable "autoscaling_cpu_target" {
  type        = number
  description = "Target average CPU utilization (%) of the service."
  default     = 60

  validation {
    condition     = var.autoscaling_cpu_target > 0 && var.autoscaling_cpu_target < 100
    error_message = "autoscaling_cpu_target must be between 1 and 99."
  }
}
