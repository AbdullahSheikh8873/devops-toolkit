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
  description = "AWS region to create the secret in."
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
# Secret
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Secret role, used in its name: <project>-<env>/<name>. Slashes build a hierarchy, e.g. \"db/app\"."
  default     = "app-db"

  validation {
    condition     = can(regex("^[a-zA-Z0-9/_+=.@-]{1,200}$", var.name)) && !startswith(var.name, "/")
    error_message = "name must be 1-200 chars of letters, digits and /_+=.@- and must not start with /."
  }
}

variable "description" {
  type        = string
  description = "Secret description. Null = a generated one."
  default     = null
}

variable "username" {
  type        = string
  description = "Value of the username field stored next to the generated password."
  default     = "app"

  validation {
    condition     = length(var.username) > 0
    error_message = "username must not be empty."
  }
}

variable "extra_fields" {
  type        = map(string)
  description = "Extra non-generated fields stored in the secret JSON, e.g. { engine = \"postgres\", host = \"...\", port = \"5432\" } as the AWS database rotation templates expect. username and password always win."
  default     = {}
  sensitive   = true
}

variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key ARN. Null = the AWS-managed aws/secretsmanager key. From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "recovery_window_in_days" {
  type        = number
  description = "Days the secret can still be restored after terraform destroy: 0 (delete immediately, no recovery) or 7-30. While it is pending deletion the name cannot be reused."
  default     = 7

  validation {
    condition     = var.recovery_window_in_days == 0 || (var.recovery_window_in_days >= 7 && var.recovery_window_in_days <= 30)
    error_message = "recovery_window_in_days must be 0 or between 7 and 30."
  }
}

variable "replica_regions" {
  type        = list(string)
  description = "Other regions to replicate the secret to (each replica is billed like a secret)."
  default     = []
}

# ---------------------------------------------------------------------------
# Generated password
# ---------------------------------------------------------------------------
variable "password_length" {
  type        = number
  description = "Length of the generated password."
  default     = 32

  validation {
    condition     = var.password_length >= 16 && var.password_length <= 128
    error_message = "password_length must be between 16 and 128."
  }
}

variable "password_special" {
  type        = bool
  description = "Include special characters (from password_override_special)."
  default     = true
}

variable "password_override_special" {
  type        = string
  description = "Special characters allowed in the password. The default leaves out / @ \" ' and space, which RDS and many connection strings reject."
  default     = "!#$%&*()-_=+[]{}<>:?"
}

# ---------------------------------------------------------------------------
# Rotation
# ---------------------------------------------------------------------------
variable "rotation_lambda_arn" {
  type        = string
  description = "ARN of a rotation Lambda (e.g. an AWS rotation template from the Serverless Application Repository). Null = no rotation. The invoke permission for Secrets Manager is created here; the Lambda's own role must allow it to read and update this secret."
  default     = null

  validation {
    condition     = var.rotation_lambda_arn == null || can(regex("^arn:aws[a-z-]*:lambda:", var.rotation_lambda_arn))
    error_message = "rotation_lambda_arn must be a Lambda function ARN."
  }
}

variable "rotation_days" {
  type        = number
  description = "Rotate every N days, at most 90 (ignored when rotation_schedule_expression is set)."
  default     = 30

  validation {
    condition     = var.rotation_days >= 1 && var.rotation_days <= 90
    error_message = "rotation_days must be between 1 and 90."
  }
}

variable "rotation_schedule_expression" {
  type        = string
  description = "Rotation schedule instead of rotation_days, e.g. \"rate(10 days)\" or \"cron(0 4 ? * SUN *)\"."
  default     = null
}

variable "rotate_immediately" {
  type        = bool
  description = "Rotate as soon as rotation is configured (true) or wait for the first scheduled window (false)."
  default     = false
}

# ---------------------------------------------------------------------------
# Access
# ---------------------------------------------------------------------------
variable "reader_principal_arns" {
  type        = list(string)
  description = "Resource policy example: IAM role ARNs (also from other accounts) allowed to read the secret. Cross-account readers also need kms_key_arn, because the AWS-managed key cannot be shared. Empty = no resource policy (IAM only)."
  default     = []

  validation {
    condition     = alltrue([for a in var.reader_principal_arns : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:(root|role/.+|user/.+)$", a))])
    error_message = "reader_principal_arns must be IAM role, user or account-root ARNs."
  }
}

variable "create_read_policy" {
  type        = bool
  description = "Create an IAM managed policy that reads only this secret, ready to attach to an application role."
  default     = true
}
