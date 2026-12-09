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
  description = "AWS region to create the database in."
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
  description = "Database subnets in at least two AZs (RDS requires two even for Single-AZ). From foundation/vpc: terraform output -json database_subnet_ids"

  validation {
    condition     = length(var.subnet_ids) >= 2 && alltrue([for id in var.subnet_ids : can(regex("^subnet-[0-9a-f]+$", id))])
    error_message = "subnet_ids must contain at least two subnet IDs (subnet-...) in different AZs."
  }
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups of the database (engine port from the app security group only). From foundation/security-groups: terraform output -raw database_security_group_id"

  validation {
    condition     = length(var.security_group_ids) > 0 && alltrue([for id in var.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))])
    error_message = "security_group_ids must contain at least one security group ID (sg-...)."
  }
}

# ---------------------------------------------------------------------------
# Engine and size
# ---------------------------------------------------------------------------
variable "engine" {
  type        = string
  description = "Database engine: postgres or mysql."
  default     = "postgres"

  validation {
    condition     = contains(["postgres", "mysql"], var.engine)
    error_message = "engine must be postgres or mysql."
  }
}

variable "engine_version" {
  type        = string
  description = "Engine version. A major version (\"17\", \"8.4\") lets RDS pick the latest minor and auto-upgrade it. Null = postgres 17 / mysql 8.4."
  default     = null

  validation {
    condition     = var.engine_version == null || can(regex("^[0-9]+(\\.[0-9]+){0,2}$", var.engine_version))
    error_message = "engine_version must look like 17, 17.6, 8.4 or 8.0.40."
  }
}

variable "instance_class" {
  type        = string
  description = "Instance class. db.t4g.micro is the cheapest Graviton class (free-tier eligible in new accounts)."
  default     = "db.t4g.micro"

  validation {
    condition     = startswith(var.instance_class, "db.")
    error_message = "instance_class must start with db. (e.g. db.t4g.micro)."
  }
}

variable "allocated_storage" {
  type        = number
  description = "Initial storage in GiB (gp3)."
  default     = 20

  validation {
    condition     = var.allocated_storage >= 20 && var.allocated_storage <= 65536
    error_message = "allocated_storage must be between 20 and 65536 GiB."
  }
}

variable "max_allocated_storage" {
  type        = number
  description = "Storage autoscaling ceiling in GiB. 0 = autoscaling off."
  default     = 0

  validation {
    condition     = var.max_allocated_storage == 0 || var.max_allocated_storage > var.allocated_storage
    error_message = "max_allocated_storage must be 0 (off) or larger than allocated_storage."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key for storage, snapshots and Performance Insights. Null = the AWS-managed aws/rds key. Fixed at creation. From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN (arn:aws:kms:...)."
  }
}

# ---------------------------------------------------------------------------
# Database and credentials
# ---------------------------------------------------------------------------
variable "db_name" {
  type        = string
  description = "Name of the initial database."
  default     = "app"

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]{0,62}$", var.db_name))
    error_message = "db_name must start with a letter and contain only letters, digits and underscores (max 63)."
  }
}

variable "username" {
  type        = string
  description = "Master user name. Its password is generated and rotated by RDS in Secrets Manager."
  default     = "dbadmin"

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]{0,15}$", var.username)) && !contains(["admin", "postgres", "rdsadmin", "root"], lower(var.username))
    error_message = "username must be 1-16 letters, digits or underscores, start with a letter, and not be a reserved name (admin, postgres, rdsadmin, root)."
  }
}

variable "master_user_secret_kms_key_arn" {
  type        = string
  description = "KMS key for the Secrets Manager secret holding the master password. Null = the aws/secretsmanager key."
  default     = null

  validation {
    condition     = var.master_user_secret_kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.master_user_secret_kms_key_arn))
    error_message = "master_user_secret_kms_key_arn must be a KMS key ARN (arn:aws:kms:...)."
  }
}

variable "port" {
  type        = number
  description = "Listener port. Null = engine default (5432 postgres, 3306 mysql)."
  default     = null

  validation {
    condition     = var.port == null || try(var.port >= 1150 && var.port <= 65535, false)
    error_message = "port must be between 1150 and 65535."
  }
}

variable "parameters" {
  type = list(object({
    name         = string
    value        = string
    apply_method = optional(string, "pending-reboot")
  }))
  description = "Extra DB parameters, merged over the folder defaults (TLS enforced, slow-query logging). apply_method: immediate (dynamic parameters only) or pending-reboot."
  default     = []

  validation {
    condition     = alltrue([for p in var.parameters : contains(["immediate", "pending-reboot"], p.apply_method)])
    error_message = "Each parameter apply_method must be immediate or pending-reboot."
  }
}

# ---------------------------------------------------------------------------
# Availability, backups and protection
# ---------------------------------------------------------------------------
variable "multi_az" {
  type        = bool
  description = "Standby replica in a second AZ with automatic failover. Doubles the instance and storage cost."
  default     = false
}

variable "backup_retention_period" {
  type        = number
  description = "Days of automated backups (point-in-time restore window). Backup storage up to the database size is free."
  default     = 7

  validation {
    condition     = var.backup_retention_period >= 1 && var.backup_retention_period <= 35
    error_message = "backup_retention_period must be between 1 and 35 days."
  }
}

variable "backup_window" {
  type        = string
  description = "Daily UTC window for automated backups (hh24:mi-hh24:mi, at least 30 minutes, not overlapping maintenance_window)."
  default     = "03:00-04:00"

  validation {
    condition     = can(regex("^([01][0-9]|2[0-3]):[0-5][0-9]-([01][0-9]|2[0-3]):[0-5][0-9]$", var.backup_window))
    error_message = "backup_window must look like 03:00-04:00."
  }
}

variable "maintenance_window" {
  type        = string
  description = "Weekly UTC maintenance window (ddd:hh24:mi-ddd:hh24:mi)."
  default     = "sun:04:30-sun:05:30"

  validation {
    condition     = can(regex("^(mon|tue|wed|thu|fri|sat|sun):([01][0-9]|2[0-3]):[0-5][0-9]-(mon|tue|wed|thu|fri|sat|sun):([01][0-9]|2[0-3]):[0-5][0-9]$", var.maintenance_window))
    error_message = "maintenance_window must look like sun:04:30-sun:05:30."
  }
}

variable "deletion_protection" {
  type        = bool
  description = "Block deletion of the instance. Off for easy cleanup; turn on for production."
  default     = false
}

variable "skip_final_snapshot" {
  type        = bool
  description = "Delete without a final snapshot. true for easy cleanup; set false in production."
  default     = true
}

variable "apply_immediately" {
  type        = bool
  description = "Apply modifications now instead of in the next maintenance window (may restart the instance)."
  default     = false
}

# ---------------------------------------------------------------------------
# Monitoring
# ---------------------------------------------------------------------------
variable "enable_performance_insights" {
  type        = bool
  description = "Performance Insights (query-level load analysis). 7 days of history are free. MySQL on db.t4g.micro/small does not support it."
  default     = false
}

variable "performance_insights_retention_period" {
  type        = number
  description = "Performance Insights retention in days: 7 (free) or a multiple of 31 up to 731."
  default     = 7

  validation {
    condition     = var.performance_insights_retention_period == 7 || (var.performance_insights_retention_period % 31 == 0 && var.performance_insights_retention_period <= 731)
    error_message = "performance_insights_retention_period must be 7 or a multiple of 31 up to 731."
  }
}

variable "monitoring_interval" {
  type        = number
  description = "Enhanced Monitoring interval in seconds (OS metrics, billed as CloudWatch Logs). 0 = off."
  default     = 0

  validation {
    condition     = contains([0, 1, 5, 10, 15, 30, 60], var.monitoring_interval)
    error_message = "monitoring_interval must be one of 0, 1, 5, 10, 15, 30, 60."
  }
}

variable "cloudwatch_logs_exports" {
  type        = list(string)
  description = "Database logs to publish to CloudWatch Logs. Null = postgresql (postgres) or error + slowquery (mysql)."
  default     = null

  validation {
    condition     = var.cloudwatch_logs_exports == null || alltrue([for l in coalesce(var.cloudwatch_logs_exports, []) : contains(["postgresql", "upgrade", "iam-db-auth-error", "error", "general", "slowquery", "audit"], l)])
    error_message = "cloudwatch_logs_exports may contain postgresql, upgrade, iam-db-auth-error (postgres) or error, general, slowquery, audit, iam-db-auth-error (mysql)."
  }
}

variable "log_retention_days" {
  type        = number
  description = "Retention of the exported database log groups, in days."
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a CloudWatch Logs retention value (1, 3, 5, 7, 14, 30, 60, 90, ...)."
  }
}
