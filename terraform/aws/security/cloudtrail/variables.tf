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
  description = "Home region of the trail and its bucket. The trail still records every region."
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
# Trail
# ---------------------------------------------------------------------------
variable "enable_logging" {
  type        = bool
  description = "Start logging. false keeps the trail but stops recording."
  default     = true
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key ARN for SSE-KMS on log files (and the bucket default). The key policy must allow cloudtrail.amazonaws.com (security/kms service_principals). Null = SSE-S3. Readers then also need kms:Decrypt."
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "s3_key_prefix" {
  type        = string
  description = "Optional prefix for log files in the bucket (no leading or trailing slash)."
  default     = null

  validation {
    condition     = var.s3_key_prefix == null || can(regex("^[a-zA-Z0-9!_.*'()-]+(/[a-zA-Z0-9!_.*'()-]+)*$", var.s3_key_prefix))
    error_message = "s3_key_prefix must not start or end with a slash."
  }
}

variable "enable_insights" {
  type        = bool
  description = "CloudTrail Insights on API call rate and error rate (detects unusual activity; $0.35 per 100,000 events analysed)."
  default     = false
}

# ---------------------------------------------------------------------------
# S3 data events
# ---------------------------------------------------------------------------
variable "enable_s3_data_events" {
  type        = bool
  description = "Record S3 object-level API calls (GetObject, PutObject, DeleteObject). Billed at $0.10 per 100,000 events."
  default     = false
}

variable "s3_data_event_bucket_arns" {
  type        = list(string)
  description = "Buckets to record data events for, e.g. [\"arn:aws:s3:::acme-dev-data-abc123\"]. Empty = every bucket except the trail's own."
  default     = []

  validation {
    condition     = alltrue([for b in var.s3_data_event_bucket_arns : can(regex("^arn:aws[a-z-]*:s3:::[a-z0-9.-]+$", b))])
    error_message = "s3_data_event_bucket_arns must be bucket ARNs without a trailing slash, e.g. arn:aws:s3:::my-bucket."
  }
}

variable "s3_data_events_write_only" {
  type        = bool
  description = "Record only write data events (PutObject, DeleteObject); read events are usually the bulk of the cost."
  default     = true
}

# ---------------------------------------------------------------------------
# Log bucket
# ---------------------------------------------------------------------------
variable "log_transition_to_glacier_days" {
  type        = number
  description = "Move log files to Glacier Instant Retrieval after N days. 0 = never."
  default     = 90

  validation {
    condition     = var.log_transition_to_glacier_days >= 0
    error_message = "log_transition_to_glacier_days must be 0 or more."
  }
}

variable "log_expiration_days" {
  type        = number
  description = "Delete log files after N days. 0 = keep forever. Many standards require 365 days or more."
  default     = 365

  validation {
    condition     = var.log_expiration_days >= 0
    error_message = "log_expiration_days must be 0 or more."
  }
}

variable "deny_log_deletion" {
  type        = bool
  description = "Bucket policy that denies DeleteObject for everyone (lifecycle expiry still works). Recommended in production; for stronger protection use S3 Object Lock on a new bucket."
  default     = false
}

variable "force_destroy" {
  type        = bool
  description = "Let terraform destroy delete the bucket with all log files. Set false in production."
  default     = true
}

# ---------------------------------------------------------------------------
# CloudWatch Logs
# ---------------------------------------------------------------------------
variable "enable_cloudwatch_logs" {
  type        = bool
  description = "Also deliver events to a CloudWatch log group (needed for metric filters and alarms, e.g. in monitoring/cloudwatch)."
  default     = true
}

variable "cloudwatch_log_retention_days" {
  type        = number
  description = "Retention of the CloudWatch log group in days (S3 keeps the long-term copy)."
  default     = 90

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.cloudwatch_log_retention_days)
    error_message = "cloudwatch_log_retention_days must be a CloudWatch Logs retention value (1, 3, 5, 7, 14, 30, 60, 90, ...)."
  }
}

variable "cloudwatch_kms_key_arn" {
  type        = string
  description = "KMS key ARN for the CloudWatch log group. Its policy must allow logs.<region>.amazonaws.com. Null = AWS-owned key."
  default     = null

  validation {
    condition     = var.cloudwatch_kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.cloudwatch_kms_key_arn))
    error_message = "cloudwatch_kms_key_arn must be a KMS key ARN."
  }
}
