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
  description = "AWS region to create the build project in."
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
# Project
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Build project role, used in its name: <project>-<env>-<name>."
  default     = "docker-build"

  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,40}$", var.name))
    error_message = "name must be 1-40 chars: letters, digits, _ and -."
  }
}

variable "ecr_repository_url" {
  type        = string
  description = "ECR repository URL the image is pushed to, e.g. 111122223333.dkr.ecr.us-east-1.amazonaws.com/acme-dev-app. From storage/ecr: terraform output -json repository_urls."

  validation {
    condition     = can(regex("^[0-9]{12}\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com(\\.cn)?/[a-z0-9._/-]+$", var.ecr_repository_url))
    error_message = "ecr_repository_url must look like <account>.dkr.ecr.<region>.amazonaws.com/<repository>."
  }
}

variable "container_name" {
  type        = string
  description = "Container name written to imagedefinitions.json for ECS deployments (compute/ecs: terraform output -raw container_name)."
  default     = "app"
}

variable "dockerfile_path" {
  type        = string
  description = "Path of the Dockerfile in the repository (DOCKERFILE_PATH in the build)."
  default     = "Dockerfile"
}

# ---------------------------------------------------------------------------
# Source
# ---------------------------------------------------------------------------
variable "source_type" {
  type        = string
  description = "CODEPIPELINE (source comes from cicd/codepipeline, default) or GITHUB (the project clones source_location itself; start builds manually or add a webhook)."
  default     = "CODEPIPELINE"

  validation {
    condition     = contains(["CODEPIPELINE", "GITHUB"], var.source_type)
    error_message = "source_type must be CODEPIPELINE or GITHUB."
  }
}

variable "source_location" {
  type        = string
  description = "GITHUB only: HTTPS clone URL, e.g. https://github.com/acme/app.git."
  default     = null

  validation {
    condition     = var.source_location == null || can(regex("^https://github\\.com/[^/]+/[^/]+(\\.git)?$", var.source_location))
    error_message = "source_location must be an https://github.com/<owner>/<repo>(.git) URL."
  }

  validation {
    condition     = var.source_type == "CODEPIPELINE" || var.source_location != null
    error_message = "source_type = GITHUB needs source_location."
  }
}

variable "source_version" {
  type        = string
  description = "GITHUB only: branch, tag or commit to build by default."
  default     = "main"
}

variable "github_connection_arn" {
  type        = string
  description = "GITHUB only: CodeConnections (CodeStar) connection ARN used to clone private repositories. From cicd/codepipeline: terraform output -raw connection_arn. Null = public repository or credentials imported into CodeBuild."
  default     = null

  validation {
    condition     = var.github_connection_arn == null || can(regex("^arn:aws[a-z-]*:(codestar-connections|codeconnections):", var.github_connection_arn))
    error_message = "github_connection_arn must be a CodeConnections / CodeStar connection ARN."
  }
}

variable "buildspec" {
  type        = string
  description = "Buildspec path in the repository or inline YAML. Null = buildspec.yml at the repository root (copy the sample from this folder)."
  default     = null
}

# ---------------------------------------------------------------------------
# Build environment
# ---------------------------------------------------------------------------
variable "build_image" {
  type        = string
  description = "CodeBuild image. aws/codebuild/standard:7.0 is the Ubuntu standard image with Docker; check the CodeBuild docs for newer versions."
  default     = "aws/codebuild/standard:7.0"
}

variable "environment_type" {
  type        = string
  description = "LINUX_CONTAINER (x86_64) or ARM_CONTAINER (Graviton, needs an aarch64 image such as aws/codebuild/amazonlinux-aarch64-standard:3.0)."
  default     = "LINUX_CONTAINER"

  validation {
    condition     = contains(["LINUX_CONTAINER", "ARM_CONTAINER"], var.environment_type)
    error_message = "environment_type must be LINUX_CONTAINER or ARM_CONTAINER."
  }
}

variable "compute_type" {
  type        = string
  description = "Build host size: BUILD_GENERAL1_SMALL (3 GB, 2 vCPU), _MEDIUM (7 GB, 4 vCPU), _LARGE (15 GB, 8 vCPU)."
  default     = "BUILD_GENERAL1_SMALL"

  validation {
    condition     = contains(["BUILD_GENERAL1_SMALL", "BUILD_GENERAL1_MEDIUM", "BUILD_GENERAL1_LARGE", "BUILD_GENERAL1_XLARGE", "BUILD_GENERAL1_2XLARGE"], var.compute_type)
    error_message = "compute_type must be one of BUILD_GENERAL1_SMALL, _MEDIUM, _LARGE, _XLARGE, _2XLARGE."
  }
}

variable "privileged_mode" {
  type        = bool
  description = "Run the Docker daemon inside the build container (required for docker build)."
  default     = true
}

variable "build_timeout_minutes" {
  type        = number
  description = "Build timeout in minutes (5-2160)."
  default     = 30

  validation {
    condition     = var.build_timeout_minutes >= 5 && var.build_timeout_minutes <= 2160
    error_message = "build_timeout_minutes must be between 5 and 2160."
  }
}

variable "queued_timeout_minutes" {
  type        = number
  description = "Minutes a build may wait in the queue (5-480)."
  default     = 60

  validation {
    condition     = var.queued_timeout_minutes >= 5 && var.queued_timeout_minutes <= 480
    error_message = "queued_timeout_minutes must be between 5 and 480."
  }
}

variable "environment_variables" {
  type        = map(string)
  description = "Extra plain-text environment variables. Never put secrets here; use parameter_store_variables."
  default     = {}
}

variable "parameter_store_variables" {
  type        = map(string)
  description = "Environment variables read from SSM Parameter Store at build time: { VAR_NAME = \"/acme/dev/app/api-key\" }. The role gets ssm:GetParameters on exactly these names (security/ssm-parameter-store)."
  default     = {}

  validation {
    condition     = alltrue([for n in values(var.parameter_store_variables) : startswith(n, "/")])
    error_message = "parameter_store_variables values must be full parameter names starting with /."
  }
}

variable "encryption_key_arn" {
  type        = string
  description = "KMS key ARN for build artifacts. Null = AWS-managed aws/s3 key."
  default     = null

  validation {
    condition     = var.encryption_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.encryption_key_arn))
    error_message = "encryption_key_arn must be a KMS key ARN."
  }
}

variable "additional_policy_arns" {
  type        = list(string)
  description = "Extra IAM policies for the build role (e.g. to run integration tests against other services)."
  default     = []
}

# ---------------------------------------------------------------------------
# Cache and logs
# ---------------------------------------------------------------------------
variable "enable_s3_cache" {
  type        = bool
  description = "Use an S3 bucket as build cache (shared by all build hosts). false = LOCAL Docker layer and source cache (free, only reused when the same host is warm)."
  default     = false
}

variable "s3_cache_expiration_days" {
  type        = number
  description = "Delete S3 cache objects after N days."
  default     = 14

  validation {
    condition     = var.s3_cache_expiration_days >= 1
    error_message = "s3_cache_expiration_days must be at least 1."
  }
}

variable "log_retention_days" {
  type        = number
  description = "Build log retention in days."
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a CloudWatch Logs retention value (1, 3, 5, 7, 14, 30, 60, 90, ...)."
  }
}

variable "log_kms_key_arn" {
  type        = string
  description = "KMS key ARN for the build log group (key policy must allow logs.<region>.amazonaws.com). Null = AWS-owned key."
  default     = null

  validation {
    condition     = var.log_kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.log_kms_key_arn))
    error_message = "log_kms_key_arn must be a KMS key ARN."
  }
}

# ---------------------------------------------------------------------------
# Optional VPC (to reach private package mirrors, databases for tests, ...)
# ---------------------------------------------------------------------------
variable "vpc_id" {
  type        = string
  description = "Run builds inside this VPC. Needs private subnets with a NAT gateway or VPC endpoints (ECR, S3, Logs) to reach AWS and the internet. Null = CodeBuild-managed network."
  default     = null
}

variable "subnet_ids" {
  type        = list(string)
  description = "Private subnet IDs for VPC builds (foundation/vpc: terraform output -json private_subnet_ids)."
  default     = []

  validation {
    condition     = var.vpc_id == null || length(var.subnet_ids) > 0
    error_message = "VPC builds (vpc_id set) need at least one subnet in subnet_ids."
  }
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups for VPC builds (outbound HTTPS needed)."
  default     = []

  validation {
    condition     = var.vpc_id == null || length(var.security_group_ids) > 0
    error_message = "VPC builds (vpc_id set) need at least one security group in security_group_ids."
  }
}
