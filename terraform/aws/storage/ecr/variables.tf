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
  description = "AWS region to create the repositories in."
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
# Repositories
# ---------------------------------------------------------------------------
variable "repository_names" {
  type        = list(string)
  description = "Repositories to create, each as <project>-<env>/<name> (e.g. acme-dev/api)."
  default     = ["app"]

  validation {
    condition     = length(var.repository_names) > 0 && length(var.repository_names) == length(distinct(var.repository_names))
    error_message = "repository_names must contain at least one name, without duplicates."
  }

  validation {
    condition     = alltrue([for n in var.repository_names : can(regex("^[a-z0-9]+(?:[._-][a-z0-9]+)*(?:/[a-z0-9]+(?:[._-][a-z0-9]+)*)*$", n))])
    error_message = "Repository names may contain lowercase letters, digits, and . _ - / as separators (e.g. api, web/frontend)."
  }
}

variable "enable_immutable_tags" {
  type        = bool
  description = "Make image tags immutable: a pushed tag can never point to another image. Push unique tags (git SHA, version)."
  default     = true
}

variable "immutable_tag_exclusions" {
  type        = list(string)
  description = "Tag wildcards that stay mutable while every other tag is immutable, e.g. [\"latest\", \"dev-*\"]. Only used with enable_immutable_tags."
  default     = []

  validation {
    condition     = length(var.immutable_tag_exclusions) <= 5
    error_message = "ECR accepts at most 5 immutable_tag_exclusions."
  }
}

variable "scan_on_push" {
  type        = bool
  description = "Run ECR basic vulnerability scanning on every push (free)."
  default     = true
}

variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key for image encryption. Null = AES256 (S3-managed keys). Fixed at creation: changing it replaces the repositories. From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN (arn:aws:kms:...)."
  }
}

variable "force_delete" {
  type        = bool
  description = "Let terraform destroy delete repositories that still contain images. Set false in production."
  default     = true
}

# ---------------------------------------------------------------------------
# Lifecycle policy
# ---------------------------------------------------------------------------
variable "max_image_count" {
  type        = number
  description = "Keep only the most recent N images per repository (tagged or not); older ones expire."
  default     = 30

  validation {
    condition     = var.max_image_count >= 1 && var.max_image_count <= 10000
    error_message = "max_image_count must be between 1 and 10000."
  }
}

variable "untagged_image_expiry_days" {
  type        = number
  description = "Expire untagged images (left behind by re-pushed tags and multi-arch builds) this many days after push."
  default     = 7

  validation {
    condition     = var.untagged_image_expiry_days >= 1
    error_message = "untagged_image_expiry_days must be >= 1."
  }
}

# ---------------------------------------------------------------------------
# Cross-account access
# ---------------------------------------------------------------------------
variable "pull_account_ids" {
  type        = list(string)
  description = "Other AWS account IDs allowed to pull from every repository (e.g. prod pulling images built in a tools account). Empty = no repository policy."
  default     = []

  validation {
    condition     = alltrue([for id in var.pull_account_ids : can(regex("^[0-9]{12}$", id))])
    error_message = "pull_account_ids must contain 12-digit AWS account IDs."
  }
}
