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
  description = "AWS region to create the key in. A key can only encrypt data in its own region (unless multi_region = true)."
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
# Key
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Key role, used in the alias: alias/<project>-<env>-<name>."
  default     = "app"

  validation {
    condition     = can(regex("^[a-zA-Z0-9/_-]{1,40}$", var.name))
    error_message = "name must be 1-40 chars: letters, digits, /, _ and -."
  }
}

variable "description" {
  type        = string
  description = "Key description. Null = \"<project>-<env> <name> customer-managed key\"."
  default     = null
}

variable "enable_key_rotation" {
  type        = bool
  description = "Rotate the key material automatically. Old material stays available for decryption, so rotation never breaks existing data."
  default     = true
}

variable "rotation_period_in_days" {
  type        = number
  description = "Days between automatic rotations (90-2560)."
  default     = 365

  validation {
    condition     = var.rotation_period_in_days >= 90 && var.rotation_period_in_days <= 2560
    error_message = "rotation_period_in_days must be between 90 and 2560."
  }
}

variable "deletion_window_in_days" {
  type        = number
  description = "Waiting period (7-30 days) between terraform destroy and the real deletion of the key. Data encrypted with the key is unreadable once it is deleted."
  default     = 7

  validation {
    condition     = var.deletion_window_in_days >= 7 && var.deletion_window_in_days <= 30
    error_message = "deletion_window_in_days must be between 7 and 30."
  }
}

variable "multi_region" {
  type        = bool
  description = "Create a multi-Region primary key (replicas are created separately with aws_kms_replica_key). Cannot be changed after creation."
  default     = false
}

variable "additional_aliases" {
  type        = list(string)
  description = "Extra alias names without the alias/ prefix, e.g. [\"acme-dev-logs\"]."
  default     = []

  validation {
    condition     = alltrue([for a in var.additional_aliases : can(regex("^[a-zA-Z0-9/_-]{1,250}$", a)) && !startswith(a, "aws/")])
    error_message = "additional_aliases must be names without the alias/ prefix and must not start with aws/."
  }
}

# ---------------------------------------------------------------------------
# Key policy principals
# ---------------------------------------------------------------------------
variable "admin_principal_arns" {
  type        = list(string)
  description = "IAM role/user ARNs that may manage the key (but not use it to encrypt or decrypt). Empty = managed only through IAM policies in this account."
  default     = []

  validation {
    condition     = alltrue([for a in var.admin_principal_arns : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:(root|role/.+|user/.+)$", a))])
    error_message = "admin_principal_arns must be IAM role, user or account-root ARNs."
  }
}

variable "usage_principal_arns" {
  type        = list(string)
  description = "IAM role/user ARNs that may encrypt, decrypt and create grants for AWS resources (EBS, RDS, ...). May include other accounts' roles for cross-account use."
  default     = []

  validation {
    condition     = alltrue([for a in var.usage_principal_arns : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:(root|role/.+|user/.+)$", a))])
    error_message = "usage_principal_arns must be IAM role, user or account-root ARNs."
  }
}

variable "service_principals" {
  type        = list(string)
  description = "AWS services that may use the key on behalf of this account, e.g. [\"sns.amazonaws.com\", \"events.amazonaws.com\", \"cloudwatch.amazonaws.com\", \"cloudtrail.amazonaws.com\", \"logs.us-east-1.amazonaws.com\"]. CloudWatch Logs must be the regional principal of this key's region."
  default     = []

  validation {
    condition     = alltrue([for p in var.service_principals : endswith(p, ".amazonaws.com")])
    error_message = "service_principals must be service principals such as sns.amazonaws.com."
  }
}
