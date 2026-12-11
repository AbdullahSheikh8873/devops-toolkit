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
  description = "AWS region of the pipeline, the CodeBuild project and the deploy targets."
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
# Pipeline
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Pipeline role, used in its name: <project>-<env>-<name>."
  default     = "app"

  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,40}$", var.name))
    error_message = "name must be 1-40 chars: letters, digits, _ and -."
  }
}

variable "execution_mode" {
  type        = string
  description = "SUPERSEDED (newer runs replace waiting ones), QUEUED (every run in order) or PARALLEL."
  default     = "SUPERSEDED"

  validation {
    condition     = contains(["SUPERSEDED", "QUEUED", "PARALLEL"], var.execution_mode)
    error_message = "execution_mode must be SUPERSEDED, QUEUED or PARALLEL."
  }
}

# ---------------------------------------------------------------------------
# Source: GitHub through CodeConnections
# ---------------------------------------------------------------------------
variable "create_connection" {
  type        = bool
  description = "Create a GitHub connection (approve it once in the console). false = reuse connection_arn."
  default     = true
}

variable "connection_arn" {
  type        = string
  description = "Existing CodeConnections / CodeStar connection ARN, used when create_connection = false."
  default     = null

  validation {
    condition     = var.connection_arn == null || can(regex("^arn:aws[a-z-]*:(codestar-connections|codeconnections):", var.connection_arn))
    error_message = "connection_arn must be a CodeConnections / CodeStar connection ARN."
  }

  validation {
    condition     = var.create_connection || var.connection_arn != null
    error_message = "Set connection_arn when create_connection = false."
  }
}

variable "github_owner" {
  type        = string
  description = "GitHub user or organization that owns the repository."

  validation {
    condition     = can(regex("^[A-Za-z0-9-]{1,39}$", var.github_owner))
    error_message = "github_owner must be a GitHub user or organization name."
  }
}

variable "github_repository" {
  type        = string
  description = "Repository name (without the owner)."

  validation {
    condition     = can(regex("^[A-Za-z0-9._-]{1,100}$", var.github_repository))
    error_message = "github_repository must be a repository name without the owner."
  }
}

variable "branch" {
  type        = string
  description = "Branch that triggers the pipeline and is deployed."
  default     = "main"
}

variable "trigger_file_paths" {
  type        = list(string)
  description = "Only start the pipeline when a push changes these paths (glob patterns, e.g. [\"src/**\", \"Dockerfile\"]). Empty = every push to the branch."
  default     = []
}

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
variable "codebuild_project_name" {
  type        = string
  description = "CodeBuild project of the Build stage (cicd/codebuild: terraform output -raw project_name). It must use source_type = CODEPIPELINE."
}

variable "codebuild_service_role_name" {
  type        = string
  description = "Role of that CodeBuild project (cicd/codebuild: terraform output -raw service_role_name). An inline policy for this pipeline's artifact bucket is added to it. Null = grant it yourself."
  default     = null
}

# ---------------------------------------------------------------------------
# Approval
# ---------------------------------------------------------------------------
variable "enable_manual_approval" {
  type        = bool
  description = "Add a manual approval stage between Build and Deploy."
  default     = false
}

variable "approval_sns_topic_arn" {
  type        = string
  description = "SNS topic notified when an approval is waiting (messaging/sns: terraform output -raw topic_arn)."
  default     = null

  validation {
    condition     = var.approval_sns_topic_arn == null || can(regex("^arn:aws[a-z-]*:sns:", var.approval_sns_topic_arn))
    error_message = "approval_sns_topic_arn must be an SNS topic ARN."
  }
}

# ---------------------------------------------------------------------------
# Deploy
# ---------------------------------------------------------------------------
variable "deploy_target" {
  type        = string
  description = "Deploy stage: ecs (rolling update of an ECS service from imagedefinitions.json), codedeploy-ec2 (in-place to EC2/ASG via cicd/codedeploy), codedeploy-ecs (ECS blue/green via cicd/codedeploy) or none (build only)."
  default     = "ecs"

  validation {
    condition     = contains(["ecs", "codedeploy-ec2", "codedeploy-ecs", "none"], var.deploy_target)
    error_message = "deploy_target must be ecs, codedeploy-ec2, codedeploy-ecs or none."
  }
}

variable "ecs_cluster_name" {
  type        = string
  description = "deploy_target = ecs: cluster name (compute/ecs: terraform output -raw cluster_name)."
  default     = null

  validation {
    condition     = var.deploy_target != "ecs" || var.ecs_cluster_name != null
    error_message = "deploy_target = ecs needs ecs_cluster_name."
  }
}

variable "ecs_service_name" {
  type        = string
  description = "deploy_target = ecs: service name (compute/ecs: terraform output -raw service_name)."
  default     = null

  validation {
    condition     = var.deploy_target != "ecs" || var.ecs_service_name != null
    error_message = "deploy_target = ecs needs ecs_service_name."
  }
}

variable "ecs_pass_role_arns" {
  type        = list(string)
  description = "ECS deploys: task and execution role ARNs the pipeline may pass when it registers a new task definition (compute/ecs: task_role_arn, execution_role_arn)."
  default     = []

  validation {
    condition     = !contains(["ecs", "codedeploy-ecs"], var.deploy_target) || length(var.ecs_pass_role_arns) > 0
    error_message = "ECS deploy targets need ecs_pass_role_arns (task and execution role ARNs)."
  }

  validation {
    condition     = alltrue([for a in var.ecs_pass_role_arns : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/", a))])
    error_message = "ecs_pass_role_arns must be IAM role ARNs."
  }
}

variable "codedeploy_application_name" {
  type        = string
  description = "deploy_target = codedeploy-*: CodeDeploy application (cicd/codedeploy: ec2_application_name or ecs_application_name)."
  default     = null

  validation {
    condition     = !contains(["codedeploy-ec2", "codedeploy-ecs"], var.deploy_target) || var.codedeploy_application_name != null
    error_message = "CodeDeploy deploy targets need codedeploy_application_name."
  }
}

variable "codedeploy_deployment_group_name" {
  type        = string
  description = "deploy_target = codedeploy-*: deployment group (cicd/codedeploy: ec2_deployment_group_name or ecs_deployment_group_name)."
  default     = null

  validation {
    condition     = !contains(["codedeploy-ec2", "codedeploy-ecs"], var.deploy_target) || var.codedeploy_deployment_group_name != null
    error_message = "CodeDeploy deploy targets need codedeploy_deployment_group_name."
  }
}

# ---------------------------------------------------------------------------
# Artifacts
# ---------------------------------------------------------------------------
variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key ARN for artifacts (bucket default and artifact store). The pipeline and CodeBuild roles get permission here; the key policy must allow this account's IAM (security/kms default). Null = aws/s3."
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "artifact_expiration_days" {
  type        = number
  description = "Delete pipeline artifacts after N days."
  default     = 30

  validation {
    condition     = var.artifact_expiration_days >= 1
    error_message = "artifact_expiration_days must be at least 1."
  }
}

variable "force_destroy" {
  type        = bool
  description = "Let terraform destroy delete the artifact bucket with its content (artifacts are reproducible)."
  default     = true
}
