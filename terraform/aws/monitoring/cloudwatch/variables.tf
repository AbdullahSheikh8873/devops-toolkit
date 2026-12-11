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
  description = "AWS region of the monitored resources (alarms and dashboards are regional)."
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
# Notifications
# ---------------------------------------------------------------------------
variable "alarm_topic_arns" {
  type        = list(string)
  description = "SNS topics notified when an alarm fires. The topic must allow cloudwatch.amazonaws.com to publish (messaging/sns publisher_service_principals) and, if encrypted, use a customer-managed key. From messaging/sns: terraform output -raw topic_arn. Empty = alarms without actions."
  default     = []

  validation {
    condition     = alltrue([for a in var.alarm_topic_arns : can(regex("^arn:aws[a-z-]*:sns:", a))])
    error_message = "alarm_topic_arns must be SNS topic ARNs."
  }
}

variable "send_ok_notifications" {
  type        = bool
  description = "Also notify the topics when an alarm returns to OK."
  default     = true
}

# ---------------------------------------------------------------------------
# Log groups and metric filters
# ---------------------------------------------------------------------------
variable "log_groups" {
  type = map(object({
    retention_in_days = optional(number, 14)
    kms_key_arn       = optional(string)
    log_group_class   = optional(string, "STANDARD")
  }))
  description = "Log groups by key, named /<project>/<env>/<key>. kms_key_arn needs a key that allows logs.<region>.amazonaws.com (security/kms). log_group_class INFREQUENT_ACCESS halves ingestion cost but has no metric filters."
  default = {
    app = {}
  }

  validation {
    condition = alltrue([for g in values(var.log_groups) : contains(
      [1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653],
    g.retention_in_days)])
    error_message = "retention_in_days must be a CloudWatch Logs retention value (1, 3, 5, 7, 14, 30, 60, 90, ...)."
  }

  validation {
    condition     = alltrue([for g in values(var.log_groups) : contains(["STANDARD", "INFREQUENT_ACCESS"], g.log_group_class)])
    error_message = "log_group_class must be STANDARD or INFREQUENT_ACCESS."
  }
}

variable "metric_filters" {
  type = map(object({
    log_group_key  = optional(string)
    log_group_name = optional(string)
    pattern        = string
    metric_name    = optional(string)
    namespace      = optional(string)
    threshold      = optional(number, 1)
    period         = optional(number, 300)
  }))
  description = "Metric filters with one alarm each, by key. Point at a log group of this folder (log_group_key) or any existing one (log_group_name, e.g. the CloudTrail log group). The metric counts matching lines (namespace <project>/<env> by default)."
  default = {
    app-errors = {
      log_group_key = "app"
      pattern       = "?ERROR ?Error ?error"
      threshold     = 5
    }
  }

  validation {
    condition     = alltrue([for f in values(var.metric_filters) : (f.log_group_key == null) != (f.log_group_name == null)])
    error_message = "Each metric filter needs exactly one of log_group_key or log_group_name."
  }

  validation {
    condition     = alltrue([for f in values(var.metric_filters) : f.log_group_key == null || contains(keys(var.log_groups), coalesce(f.log_group_key, "-"))])
    error_message = "metric_filters log_group_key must be a key of log_groups."
  }

  validation {
    condition     = alltrue([for f in values(var.metric_filters) : contains([60, 300, 900, 3600], f.period)])
    error_message = "metric_filters period must be 60, 300, 900 or 3600 seconds."
  }
}

# ---------------------------------------------------------------------------
# Metric alarms
# ---------------------------------------------------------------------------
variable "ec2_cpu_alarms" {
  type = map(object({
    instance_id        = string
    threshold          = optional(number, 80)
    period             = optional(number, 300)
    evaluation_periods = optional(number, 3)
  }))
  description = "EC2 high-CPU alarms by key. From compute/ec2: terraform output -raw instance_id."
  default     = {}

  validation {
    condition     = alltrue([for a in values(var.ec2_cpu_alarms) : can(regex("^i-[0-9a-f]{8,17}$", a.instance_id)) && a.threshold > 0 && a.threshold <= 100])
    error_message = "ec2_cpu_alarms need an instance ID (i-...) and a threshold between 1 and 100."
  }
}

variable "alb_5xx_alarms" {
  type = map(object({
    load_balancer_arn_suffix = string
    metric_name              = optional(string, "HTTPCode_Target_5XX_Count")
    threshold                = optional(number, 10)
    period                   = optional(number, 300)
    evaluation_periods       = optional(number, 1)
  }))
  description = "ALB 5xx alarms by key. load_balancer_arn_suffix from networking/alb: terraform output -raw alb_arn_suffix. metric_name: HTTPCode_Target_5XX_Count (app errors) or HTTPCode_ELB_5XX_Count (load balancer errors, e.g. no healthy targets)."
  default     = {}

  validation {
    condition     = alltrue([for a in values(var.alb_5xx_alarms) : startswith(a.load_balancer_arn_suffix, "app/") && contains(["HTTPCode_Target_5XX_Count", "HTTPCode_ELB_5XX_Count"], a.metric_name)])
    error_message = "alb_5xx_alarms need an ALB ARN suffix (app/<name>/<id>) and metric_name HTTPCode_Target_5XX_Count or HTTPCode_ELB_5XX_Count."
  }
}

variable "rds_free_storage_alarms" {
  type = map(object({
    db_instance_identifier = string
    threshold_gib          = optional(number, 2)
    evaluation_periods     = optional(number, 1)
  }))
  description = "RDS low free storage alarms by key. From database/rds: terraform output -raw db_instance_identifier."
  default     = {}

  validation {
    condition     = alltrue([for a in values(var.rds_free_storage_alarms) : length(a.db_instance_identifier) > 0 && a.threshold_gib > 0])
    error_message = "rds_free_storage_alarms need a DB instance identifier and a positive threshold_gib."
  }
}

variable "enable_composite_alarm" {
  type        = bool
  description = "Create a composite alarm that is in ALARM when any alarm of this folder is (one notification channel for paging)."
  default     = true
}

# ---------------------------------------------------------------------------
# Dashboard
# ---------------------------------------------------------------------------
variable "enable_dashboard" {
  type        = bool
  description = "Create the <project>-<env>-overview dashboard (first 3 dashboards per account are free)."
  default     = true
}
