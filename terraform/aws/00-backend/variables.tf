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
  description = "AWS region for the state bucket (and optional lock table)."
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
# State bucket
# ---------------------------------------------------------------------------
variable "bucket_name" {
  type        = string
  description = "Exact state bucket name. Leave null to use \"<project>-<environment>-tfstate-<random suffix>\" (bucket names are global)."
  default     = null

  validation {
    condition     = var.bucket_name == null || can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be a valid S3 bucket name: 3-63 lowercase letters, digits, dots and hyphens."
  }
}

variable "sse_algorithm" {
  type        = string
  description = "Server-side encryption for the state bucket: \"aws:kms\" (SSE-KMS, recommended) or \"AES256\" (SSE-S3, no KMS cost)."
  default     = "aws:kms"

  validation {
    condition     = contains(["aws:kms", "AES256"], var.sse_algorithm)
    error_message = "sse_algorithm must be \"aws:kms\" or \"AES256\"."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Existing KMS key ARN for SSE-KMS. Leave null to create a dedicated key (only used when sse_algorithm = \"aws:kms\")."
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "kms_deletion_window_in_days" {
  type        = number
  description = "Waiting period before the created KMS key is deleted after destroy."
  default     = 30

  validation {
    condition     = var.kms_deletion_window_in_days >= 7 && var.kms_deletion_window_in_days <= 30
    error_message = "kms_deletion_window_in_days must be between 7 and 30."
  }
}

variable "noncurrent_version_expiration_days" {
  type        = number
  description = "Days after which old (noncurrent) state versions are deleted."
  default     = 90

  validation {
    condition     = var.noncurrent_version_expiration_days >= 1
    error_message = "noncurrent_version_expiration_days must be at least 1."
  }
}

variable "noncurrent_versions_to_keep" {
  type        = number
  description = "Number of most recent noncurrent state versions always kept, regardless of age."
  default     = 10

  validation {
    condition     = var.noncurrent_versions_to_keep >= 0 && var.noncurrent_versions_to_keep <= 100
    error_message = "noncurrent_versions_to_keep must be between 0 and 100."
  }
}

variable "force_destroy" {
  type        = bool
  description = "Allow `terraform destroy` to delete the bucket even when it still contains state files. Keep false outside practice accounts."
  default     = false
}

# ---------------------------------------------------------------------------
# Optional DynamoDB lock table (legacy locking, Terraform < 1.10)
# ---------------------------------------------------------------------------
variable "create_dynamodb_lock_table" {
  type        = bool
  description = "Create a DynamoDB table for state locking. Only needed for Terraform < 1.10; newer versions use S3 native locking (use_lockfile = true)."
  default     = false
}

variable "dynamodb_deletion_protection" {
  type        = bool
  description = "Enable deletion protection on the DynamoDB lock table."
  default     = false
}
