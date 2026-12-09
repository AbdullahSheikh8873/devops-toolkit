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
  description = "AWS region to create the table in."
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
# Table and keys
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Table role, used in its name: <project>-<env>-<name>."
  default     = "items"

  validation {
    condition     = can(regex("^[a-zA-Z0-9_.-]{1,64}$", var.name))
    error_message = "name must be 1-64 chars: letters, digits, _ . -"
  }
}

variable "hash_key" {
  type        = string
  description = "Partition key attribute name."
  default     = "pk"
}

variable "hash_key_type" {
  type        = string
  description = "Partition key type: S (string), N (number) or B (binary)."
  default     = "S"

  validation {
    condition     = contains(["S", "N", "B"], var.hash_key_type)
    error_message = "hash_key_type must be S, N or B."
  }
}

variable "range_key" {
  type        = string
  description = "Sort key attribute name. Null = partition key only."
  default     = "sk"
}

variable "range_key_type" {
  type        = string
  description = "Sort key type: S, N or B."
  default     = "S"

  validation {
    condition     = contains(["S", "N", "B"], var.range_key_type)
    error_message = "range_key_type must be S, N or B."
  }
}

variable "global_secondary_indexes" {
  type = map(object({
    hash_key           = string
    hash_key_type      = optional(string, "S")
    range_key          = optional(string)
    range_key_type     = optional(string, "S")
    projection_type    = optional(string, "ALL")
    non_key_attributes = optional(list(string), [])
    read_capacity      = optional(number, 5)
    write_capacity     = optional(number, 5)
  }))
  description = "Global secondary indexes by name. An attribute used by both the table and an index must have the same type. read/write_capacity apply only with billing_mode = PROVISIONED."
  default     = {}

  validation {
    condition     = alltrue([for g in values(var.global_secondary_indexes) : contains(["ALL", "KEYS_ONLY", "INCLUDE"], g.projection_type) && contains(["S", "N", "B"], g.hash_key_type) && contains(["S", "N", "B"], g.range_key_type)])
    error_message = "Each index needs projection_type ALL, KEYS_ONLY or INCLUDE, and key types S, N or B."
  }

  validation {
    condition     = length(var.global_secondary_indexes) <= 20
    error_message = "A table can have at most 20 global secondary indexes."
  }
}

# ---------------------------------------------------------------------------
# Capacity
# ---------------------------------------------------------------------------
variable "billing_mode" {
  type        = string
  description = "PAY_PER_REQUEST (on-demand, pay per request, nothing when idle) or PROVISIONED (fixed read/write capacity units)."
  default     = "PAY_PER_REQUEST"

  validation {
    condition     = contains(["PAY_PER_REQUEST", "PROVISIONED"], var.billing_mode)
    error_message = "billing_mode must be PAY_PER_REQUEST or PROVISIONED."
  }
}

variable "read_capacity" {
  type        = number
  description = "Read capacity units of the table with billing_mode = PROVISIONED (25 RCU are free tier)."
  default     = 5

  validation {
    condition     = var.read_capacity >= 1
    error_message = "read_capacity must be >= 1."
  }
}

variable "write_capacity" {
  type        = number
  description = "Write capacity units of the table with billing_mode = PROVISIONED (25 WCU are free tier)."
  default     = 5

  validation {
    condition     = var.write_capacity >= 1
    error_message = "write_capacity must be >= 1."
  }
}

variable "table_class" {
  type        = string
  description = "STANDARD, or STANDARD_INFREQUENT_ACCESS (60% cheaper storage, 25% more per request) for large, rarely read tables."
  default     = "STANDARD"

  validation {
    condition     = contains(["STANDARD", "STANDARD_INFREQUENT_ACCESS"], var.table_class)
    error_message = "table_class must be STANDARD or STANDARD_INFREQUENT_ACCESS."
  }
}

# ---------------------------------------------------------------------------
# Data protection and features
# ---------------------------------------------------------------------------
variable "point_in_time_recovery_days" {
  type        = number
  description = "Continuous backups (PITR): restore to any second in the last N days."
  default     = 35

  validation {
    condition     = var.point_in_time_recovery_days >= 1 && var.point_in_time_recovery_days <= 35
    error_message = "point_in_time_recovery_days must be between 1 and 35."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key for encryption at rest. Null = the AWS-managed aws/dynamodb key. From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN (arn:aws:kms:...)."
  }
}

variable "ttl_attribute" {
  type        = string
  description = "Attribute holding an epoch-seconds expiry time; DynamoDB deletes expired items for free. Null = TTL off."
  default     = "expires_at"
}

variable "stream_view_type" {
  type        = string
  description = "DynamoDB Streams record content: KEYS_ONLY, NEW_IMAGE, OLD_IMAGE or NEW_AND_OLD_IMAGES. Null = streams off."
  default     = null

  validation {
    condition     = var.stream_view_type == null || contains(["KEYS_ONLY", "NEW_IMAGE", "OLD_IMAGE", "NEW_AND_OLD_IMAGES"], coalesce(var.stream_view_type, "x"))
    error_message = "stream_view_type must be null, KEYS_ONLY, NEW_IMAGE, OLD_IMAGE or NEW_AND_OLD_IMAGES."
  }
}

variable "deletion_protection" {
  type        = bool
  description = "Block deletion of the table. Off for easy cleanup; turn on for production."
  default     = false
}
