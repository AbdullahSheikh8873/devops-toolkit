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
  description = "AWS region to create the file system in."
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
# Network (from foundation/vpc and foundation/security-groups)
# ---------------------------------------------------------------------------
variable "subnet_ids" {
  type        = list(string)
  description = "Private subnets for the mount targets, at most one per AZ. From foundation/vpc: terraform output -json private_subnet_ids"

  validation {
    condition     = length(var.subnet_ids) > 0 && length(var.subnet_ids) == length(distinct(var.subnet_ids)) && alltrue([for id in var.subnet_ids : can(regex("^subnet-[0-9a-f]+$", id))])
    error_message = "subnet_ids must contain at least one unique subnet ID (subnet-...)."
  }
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups of the mount targets (NFS 2049 from the clients). From foundation/security-groups: terraform output -raw efs_security_group_id"

  validation {
    condition     = length(var.security_group_ids) > 0 && alltrue([for id in var.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))])
    error_message = "security_group_ids must contain at least one security group ID (sg-...)."
  }
}

# ---------------------------------------------------------------------------
# File system
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "File system role, used in its Name tag: <project>-<env>-<name>."
  default     = "shared"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,30}$", var.name))
    error_message = "name must be 1-31 chars: lowercase letters, digits and hyphens."
  }
}

variable "performance_mode" {
  type        = string
  description = "generalPurpose (lowest latency, right for almost everything) or maxIO (legacy, higher latency)."
  default     = "generalPurpose"

  validation {
    condition     = contains(["generalPurpose", "maxIO"], var.performance_mode)
    error_message = "performance_mode must be generalPurpose or maxIO."
  }
}

variable "throughput_mode" {
  type        = string
  description = "bursting (scales with stored size, no extra charge), elastic (pay per GB transferred, best for spiky loads) or provisioned."
  default     = "bursting"

  validation {
    condition     = contains(["bursting", "elastic", "provisioned"], var.throughput_mode)
    error_message = "throughput_mode must be bursting, elastic or provisioned."
  }
}

variable "provisioned_throughput_in_mibps" {
  type        = number
  description = "Throughput in MiB/s when throughput_mode = provisioned."
  default     = null

  validation {
    condition     = var.throughput_mode != "provisioned" || try(var.provisioned_throughput_in_mibps >= 1, false)
    error_message = "Set provisioned_throughput_in_mibps (>= 1) when throughput_mode = provisioned."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key for encryption at rest. Null = the AWS-managed aws/elasticfilesystem key. From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN (arn:aws:kms:...)."
  }
}

# ---------------------------------------------------------------------------
# Lifecycle management (null turns a transition off)
# ---------------------------------------------------------------------------
variable "transition_to_ia" {
  type        = string
  description = "Move files not accessed for this long to Infrequent Access. Null = never."
  default     = "AFTER_30_DAYS"

  validation {
    condition     = var.transition_to_ia == null || contains(["AFTER_1_DAY", "AFTER_7_DAYS", "AFTER_14_DAYS", "AFTER_30_DAYS", "AFTER_60_DAYS", "AFTER_90_DAYS", "AFTER_180_DAYS", "AFTER_270_DAYS", "AFTER_365_DAYS"], var.transition_to_ia)
    error_message = "transition_to_ia must be null or AFTER_1_DAY, AFTER_7_DAYS, AFTER_14_DAYS, AFTER_30_DAYS, AFTER_60_DAYS, AFTER_90_DAYS, AFTER_180_DAYS, AFTER_270_DAYS or AFTER_365_DAYS."
  }
}

variable "transition_to_archive" {
  type        = string
  description = "Move files not accessed for this long to Archive (needs throughput_mode = elastic). Null = never."
  default     = null

  validation {
    condition     = var.transition_to_archive == null || contains(["AFTER_1_DAY", "AFTER_7_DAYS", "AFTER_14_DAYS", "AFTER_30_DAYS", "AFTER_60_DAYS", "AFTER_90_DAYS", "AFTER_180_DAYS", "AFTER_270_DAYS", "AFTER_365_DAYS"], var.transition_to_archive)
    error_message = "transition_to_archive must be null or one of the AFTER_<n>_DAY(S) values."
  }

  validation {
    condition     = var.transition_to_archive == null || var.throughput_mode == "elastic"
    error_message = "transition_to_archive needs throughput_mode = elastic."
  }
}

variable "transition_to_primary_storage_class" {
  type        = string
  description = "Move a file back to Standard on its first access (AFTER_1_ACCESS). Null = it stays in IA."
  default     = "AFTER_1_ACCESS"

  validation {
    condition     = var.transition_to_primary_storage_class == null || var.transition_to_primary_storage_class == "AFTER_1_ACCESS"
    error_message = "transition_to_primary_storage_class must be null or AFTER_1_ACCESS."
  }
}

variable "enable_backup" {
  type        = bool
  description = "Turn on EFS automatic backups (AWS Backup default plan: daily, 35-day retention). Billed per GB of backup storage."
  default     = false
}

# ---------------------------------------------------------------------------
# Access
# ---------------------------------------------------------------------------
variable "access_points" {
  type = map(object({
    path           = string
    posix_uid      = optional(number, 1000)
    posix_gid      = optional(number, 1000)
    secondary_gids = optional(list(number), [])
    permissions    = optional(string, "0755")
  }))
  description = "Access points: each one pins clients to path (created with owner posix_uid:posix_gid and permissions) and runs every file operation as that POSIX user."
  default = {
    app = {
      path = "/app"
    }
  }

  validation {
    condition     = alltrue([for ap in values(var.access_points) : startswith(ap.path, "/") && can(regex("^0?[0-7]{3}$", ap.permissions))])
    error_message = "Each access point needs a path starting with / and octal permissions such as 0755."
  }
}

variable "allow_root_access" {
  type        = bool
  description = "Let NFS clients act as root (elasticfilesystem:ClientRootAccess). Off = root is squashed to nfsnobody; access points do not need it."
  default     = false
}
