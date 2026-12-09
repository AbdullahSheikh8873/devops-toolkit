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
  description = "AWS region to create the bucket in."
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
# Bucket
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Bucket role, used in its name: <project>-<env>-<name>-<random suffix>."
  default     = "data"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,19}[a-z0-9]$", var.name))
    error_message = "name must be 2-21 chars: lowercase letters, digits and hyphens, not starting or ending with a hyphen."
  }
}

variable "bucket_name" {
  type        = string
  description = "Full bucket name, overriding the generated one. Must be globally unique. Null = <project>-<env>-<name>-<random suffix>."
  default     = null

  validation {
    condition     = var.bucket_name == null || can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be 3-63 chars: lowercase letters, digits, dots and hyphens, starting and ending with a letter or digit."
  }
}

variable "force_destroy" {
  type        = bool
  description = "Let terraform destroy delete the bucket even when it still holds objects (all versions). Set false in production."
  default     = true
}

variable "enable_versioning" {
  type        = bool
  description = "Keep every version of every object (protects against overwrites and deletes). false suspends versioning."
  default     = true
}

# ---------------------------------------------------------------------------
# Encryption
# ---------------------------------------------------------------------------
variable "sse_algorithm" {
  type        = string
  description = "Default encryption: AES256 (SSE-S3, free), aws:kms (SSE-KMS) or aws:kms:dsse (dual-layer SSE-KMS)."
  default     = "AES256"

  validation {
    condition     = contains(["AES256", "aws:kms", "aws:kms:dsse"], var.sse_algorithm)
    error_message = "sse_algorithm must be AES256, aws:kms or aws:kms:dsse."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key for SSE-KMS. Null with aws:kms = the AWS-managed aws/s3 key. Ignored for AES256. From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN (arn:aws:kms:...)."
  }
}

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------
variable "lifecycle_rule" {
  type = object({
    enabled                            = optional(bool, true)
    prefix                             = optional(string, "")
    transition_to_ia_days              = optional(number, 30)
    transition_to_glacier_days         = optional(number, 90)
    glacier_storage_class              = optional(string, "GLACIER")
    expiration_days                    = optional(number, 0)
    noncurrent_version_expiration_days = optional(number, 90)
    abort_incomplete_multipart_days    = optional(number, 7)
  })
  description = "Storage-class transitions and expiry for objects under prefix (\"\" = whole bucket). Any *_days set to 0 turns that action off (except abort_incomplete_multipart_days, always >= 1 and applied to the whole bucket). glacier_storage_class: GLACIER_IR, GLACIER (Flexible Retrieval) or DEEP_ARCHIVE."
  default     = {}

  validation {
    condition     = contains(["GLACIER_IR", "GLACIER", "DEEP_ARCHIVE"], var.lifecycle_rule.glacier_storage_class)
    error_message = "lifecycle_rule.glacier_storage_class must be GLACIER_IR, GLACIER or DEEP_ARCHIVE."
  }

  validation {
    condition     = var.lifecycle_rule.transition_to_ia_days == 0 || var.lifecycle_rule.transition_to_ia_days >= 30
    error_message = "lifecycle_rule.transition_to_ia_days must be 0 (off) or >= 30 (S3 minimum for STANDARD_IA)."
  }

  validation {
    condition = (
      var.lifecycle_rule.transition_to_glacier_days == 0 ||
      var.lifecycle_rule.transition_to_ia_days == 0 ||
      var.lifecycle_rule.transition_to_glacier_days >= var.lifecycle_rule.transition_to_ia_days + 30
    )
    error_message = "lifecycle_rule.transition_to_glacier_days must be at least 30 days after transition_to_ia_days (objects stay in STANDARD_IA for 30 days minimum)."
  }

  validation {
    condition = (
      var.lifecycle_rule.expiration_days == 0 ||
      var.lifecycle_rule.expiration_days > max(var.lifecycle_rule.transition_to_ia_days, var.lifecycle_rule.transition_to_glacier_days)
    )
    error_message = "lifecycle_rule.expiration_days must be 0 (never) or later than every transition."
  }

  validation {
    condition = alltrue([
      var.lifecycle_rule.transition_to_ia_days >= 0,
      var.lifecycle_rule.transition_to_glacier_days >= 0,
      var.lifecycle_rule.expiration_days >= 0,
      var.lifecycle_rule.noncurrent_version_expiration_days >= 0,
      var.lifecycle_rule.abort_incomplete_multipart_days >= 1,
    ])
    error_message = "lifecycle_rule *_days values must be >= 0 (abort_incomplete_multipart_days >= 1)."
  }
}

# ---------------------------------------------------------------------------
# Static website variant
# ---------------------------------------------------------------------------
variable "enable_website" {
  type        = bool
  description = "Serve the bucket as an S3 static website (HTTP only). Makes every object PUBLICLY READABLE. For HTTPS and a private bucket use networking/cloudfront instead."
  default     = false
}

variable "website_index_document" {
  type        = string
  description = "Index document of the static website."
  default     = "index.html"
}

variable "website_error_document" {
  type        = string
  description = "Error document of the static website."
  default     = "error.html"
}
