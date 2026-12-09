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
  description = "AWS region to create the cache in."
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
  description = "Private or database subnets for the cache nodes (2+ AZs for Multi-AZ). From foundation/vpc: terraform output -json database_subnet_ids"

  validation {
    condition     = length(var.subnet_ids) > 0 && alltrue([for id in var.subnet_ids : can(regex("^subnet-[0-9a-f]+$", id))])
    error_message = "subnet_ids must contain at least one subnet ID (subnet-...)."
  }
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups of the cache (6379 from the app security group only). From foundation/security-groups: terraform output -raw redis_security_group_id"

  validation {
    condition     = length(var.security_group_ids) > 0 && alltrue([for id in var.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))])
    error_message = "security_group_ids must contain at least one security group ID (sg-...)."
  }
}

# ---------------------------------------------------------------------------
# Engine and nodes
# ---------------------------------------------------------------------------
variable "engine" {
  type        = string
  description = "valkey (open-source Redis fork, ~20% cheaper on ElastiCache) or redis (Redis OSS)."
  default     = "valkey"

  validation {
    condition     = contains(["valkey", "redis"], var.engine)
    error_message = "engine must be valkey or redis."
  }
}

variable "engine_version" {
  type        = string
  description = "Engine version. Null = valkey 8.0 / redis 7.1."
  default     = null

  validation {
    condition     = var.engine_version == null || can(regex("^[0-9]+\\.[0-9]+$", var.engine_version))
    error_message = "engine_version must look like 8.0 or 7.1."
  }
}

variable "node_type" {
  type        = string
  description = "Cache node type. cache.t4g.micro is the cheapest Graviton node (0.5 GiB)."
  default     = "cache.t4g.micro"

  validation {
    condition     = startswith(var.node_type, "cache.")
    error_message = "node_type must start with cache. (e.g. cache.t4g.micro)."
  }
}

variable "num_cache_clusters" {
  type        = number
  description = "Nodes in the replication group: 1 primary + (n-1) read replicas. 2+ enables automatic failover."
  default     = 1

  validation {
    condition     = var.num_cache_clusters >= 1 && var.num_cache_clusters <= 6
    error_message = "num_cache_clusters must be between 1 and 6."
  }
}

variable "enable_multi_az" {
  type        = bool
  description = "Place replicas in other AZs and fail over across AZs. Needs num_cache_clusters >= 2."
  default     = false

  validation {
    condition     = !var.enable_multi_az || var.num_cache_clusters >= 2
    error_message = "enable_multi_az needs num_cache_clusters >= 2."
  }
}

variable "port" {
  type        = number
  description = "Port the cache listens on."
  default     = 6379

  validation {
    condition     = var.port >= 1024 && var.port <= 65535
    error_message = "port must be between 1024 and 65535."
  }
}

variable "parameter_group_name" {
  type        = string
  description = "Existing parameter group. Null = the engine default (default.valkey8 / default.redis7)."
  default     = null
}

# ---------------------------------------------------------------------------
# Security
# ---------------------------------------------------------------------------
variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key for encryption at rest and the auth token secret. Null = AWS-managed keys. From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN (arn:aws:kms:...)."
  }
}

variable "secret_recovery_window_in_days" {
  type        = number
  description = "Days Secrets Manager keeps the deleted auth token secret before purging it. 0 = delete immediately (lets you re-create it under the same name)."
  default     = 0

  validation {
    condition     = var.secret_recovery_window_in_days == 0 || (var.secret_recovery_window_in_days >= 7 && var.secret_recovery_window_in_days <= 30)
    error_message = "secret_recovery_window_in_days must be 0 or between 7 and 30."
  }
}

# ---------------------------------------------------------------------------
# Backups and maintenance
# ---------------------------------------------------------------------------
variable "snapshot_retention_limit" {
  type        = number
  description = "Days of daily snapshots to keep. 0 = no automatic snapshots."
  default     = 1

  validation {
    condition     = var.snapshot_retention_limit >= 0 && var.snapshot_retention_limit <= 35
    error_message = "snapshot_retention_limit must be between 0 and 35."
  }
}

variable "snapshot_window" {
  type        = string
  description = "Daily UTC window for snapshots (hh24:mi-hh24:mi, at least 60 minutes, not overlapping maintenance_window)."
  default     = "03:00-04:00"

  validation {
    condition     = can(regex("^([01][0-9]|2[0-3]):[0-5][0-9]-([01][0-9]|2[0-3]):[0-5][0-9]$", var.snapshot_window))
    error_message = "snapshot_window must look like 03:00-04:00."
  }
}

variable "maintenance_window" {
  type        = string
  description = "Weekly UTC maintenance window (ddd:hh24:mi-ddd:hh24:mi)."
  default     = "sun:05:00-sun:06:00"

  validation {
    condition     = can(regex("^(mon|tue|wed|thu|fri|sat|sun):([01][0-9]|2[0-3]):[0-5][0-9]-(mon|tue|wed|thu|fri|sat|sun):([01][0-9]|2[0-3]):[0-5][0-9]$", var.maintenance_window))
    error_message = "maintenance_window must look like sun:05:00-sun:06:00."
  }
}

variable "apply_immediately" {
  type        = bool
  description = "Apply modifications now instead of in the next maintenance window."
  default     = false
}

variable "enable_slow_log" {
  type        = bool
  description = "Deliver the engine slow log to a CloudWatch log group."
  default     = false
}

variable "log_retention_days" {
  type        = number
  description = "Retention of the slow log group, in days."
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a CloudWatch Logs retention value (1, 3, 5, 7, 14, 30, 60, 90, ...)."
  }
}
