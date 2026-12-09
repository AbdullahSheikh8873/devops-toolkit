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
  description = "AWS region to deploy the function into."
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
# Function
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Function role, used in its name: <project>-<env>-<name>."
  default     = "hello"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "name must be 1-20 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "source_dir" {
  type        = string
  description = "Folder with the function code, zipped on every plan. Null = the sample in ./src."
  default     = null
}

variable "handler" {
  type        = string
  description = "Entry point as <file>.<function>."
  default     = "handler.lambda_handler"
}

variable "runtime" {
  type        = string
  description = "Lambda runtime."
  default     = "python3.12"

  validation {
    condition     = can(regex("^python3\\.(1[2-9])$", var.runtime))
    error_message = "runtime must be python3.12 or newer (the sample code is Python)."
  }
}

variable "architecture" {
  type        = string
  description = "Instruction set: arm64 (Graviton, ~20% cheaper per GB-second) or x86_64. Native dependencies must be built for it."
  default     = "arm64"

  validation {
    condition     = contains(["arm64", "x86_64"], var.architecture)
    error_message = "architecture must be arm64 or x86_64."
  }
}

variable "memory_size" {
  type        = number
  description = "Memory in MB (CPU scales with it)."
  default     = 128

  validation {
    condition     = var.memory_size >= 128 && var.memory_size <= 10240
    error_message = "memory_size must be between 128 and 10240 MB."
  }
}

variable "timeout" {
  type        = number
  description = "Timeout in seconds. Keep it below 30 behind API Gateway (its integration limit)."
  default     = 10

  validation {
    condition     = var.timeout >= 1 && var.timeout <= 900
    error_message = "timeout must be between 1 and 900 seconds."
  }
}

variable "environment_variables" {
  type        = map(string)
  description = "Environment variables for the function. Never put secrets here: read them from Secrets Manager / SSM at runtime."
  default = {
    GREETING  = "Hello from Lambda"
    LOG_LEVEL = "INFO"
  }
}

variable "reserved_concurrent_executions" {
  type        = number
  description = "Concurrency reserved for (and capping) this function. -1 = unreserved, 0 = throttle every invocation."
  default     = -1

  validation {
    condition     = var.reserved_concurrent_executions >= -1
    error_message = "reserved_concurrent_executions must be -1 or higher."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Optional customer-managed KMS key for environment variables. Null = the AWS-managed aws/lambda key."
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "tracing_mode" {
  type        = string
  description = "X-Ray tracing: PassThrough (off unless the caller traces) or Active."
  default     = "PassThrough"

  validation {
    condition     = contains(["PassThrough", "Active"], var.tracing_mode)
    error_message = "tracing_mode must be PassThrough or Active."
  }
}

variable "dead_letter_target_arn" {
  type        = string
  description = "SQS queue or SNS topic ARN receiving events that failed all async retries. Null = none. The role gets send/publish permission on it."
  default     = null

  validation {
    condition     = var.dead_letter_target_arn == null || can(regex("^arn:aws[a-z-]*:(sqs|sns):", var.dead_letter_target_arn))
    error_message = "dead_letter_target_arn must be an SQS queue or SNS topic ARN."
  }
}

variable "additional_policy_arns" {
  type        = list(string)
  description = "Extra managed policy ARNs for the execution role (what the code may call)."
  default     = []

  validation {
    condition     = alltrue([for arn in var.additional_policy_arns : can(regex("^arn:aws[a-z-]*:iam::", arn))])
    error_message = "additional_policy_arns must contain IAM policy ARNs."
  }
}

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
variable "log_retention_days" {
  type        = number
  description = "CloudWatch Logs retention for the function log group, in days."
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
# Optional VPC access
# ---------------------------------------------------------------------------
variable "subnet_ids" {
  type        = list(string)
  description = "Private subnets to run the function in (to reach RDS, ElastiCache ...). Empty = no VPC. From foundation/vpc: terraform output -json private_subnet_ids"
  default     = []

  validation {
    condition     = alltrue([for id in var.subnet_ids : can(regex("^subnet-[0-9a-f]+$", id))])
    error_message = "subnet_ids must contain subnet IDs (subnet-...)."
  }
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups for the function ENIs (required with subnet_ids). From foundation/security-groups: terraform output -raw app_security_group_id"
  default     = []

  validation {
    condition     = alltrue([for id in var.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))])
    error_message = "security_group_ids must contain security group IDs (sg-...)."
  }

  validation {
    condition     = length(var.subnet_ids) == 0 || length(var.security_group_ids) > 0
    error_message = "security_group_ids is required when subnet_ids is set."
  }
}

# ---------------------------------------------------------------------------
# Optional Function URL
# ---------------------------------------------------------------------------
variable "enable_function_url" {
  type        = bool
  description = "Create a Lambda Function URL (a free HTTPS endpoint, no API Gateway)."
  default     = false
}

variable "function_url_auth_type" {
  type        = string
  description = "AWS_IAM (callers sign requests with SigV4) or NONE (public: anyone on the internet can invoke and run up your bill)."
  default     = "AWS_IAM"

  validation {
    condition     = contains(["AWS_IAM", "NONE"], var.function_url_auth_type)
    error_message = "function_url_auth_type must be AWS_IAM or NONE."
  }
}

variable "function_url_cors" {
  type = object({
    allow_origins = list(string)
    allow_methods = optional(list(string), ["GET", "POST"])
    allow_headers = optional(list(string), ["content-type"])
    max_age       = optional(number, 300)
  })
  description = "CORS for the Function URL (browser calls from another origin). Null = no CORS headers."
  default     = null
}
