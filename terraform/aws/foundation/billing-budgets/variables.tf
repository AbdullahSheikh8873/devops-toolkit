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
  description = "AWS region for the provider. Budgets and Cost Explorer are global and served from us-east-1."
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
# Alerts
# ---------------------------------------------------------------------------
variable "alert_emails" {
  type        = list(string)
  description = "Email addresses that receive budget and cost anomaly alerts (max 10 per budget notification)."

  validation {
    condition     = length(var.alert_emails) > 0 && length(var.alert_emails) <= 10
    error_message = "Give between 1 and 10 email addresses."
  }

  validation {
    condition     = alltrue([for e in var.alert_emails : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", e))])
    error_message = "Every entry must be a valid email address."
  }
}

# ---------------------------------------------------------------------------
# Monthly cost budget
# ---------------------------------------------------------------------------
variable "monthly_budget_limit" {
  type        = number
  description = "Monthly cost budget for the whole account, in USD."
  default     = 10

  validation {
    condition     = var.monthly_budget_limit > 0
    error_message = "monthly_budget_limit must be greater than 0."
  }
}

variable "actual_alert_thresholds" {
  type        = list(number)
  description = "Percentages of the budget at which an alert is sent based on ACTUAL spend."
  default     = [50, 80, 100]

  validation {
    condition     = alltrue([for t in var.actual_alert_thresholds : t > 0 && t <= 1000])
    error_message = "Thresholds must be percentages between 0 and 1000."
  }
}

variable "forecast_alert_thresholds" {
  type        = list(number)
  description = "Percentages of the budget at which an alert is sent based on FORECASTED spend."
  default     = [100]

  validation {
    condition     = alltrue([for t in var.forecast_alert_thresholds : t > 0 && t <= 1000])
    error_message = "Thresholds must be percentages between 0 and 1000."
  }
}

variable "service_budgets" {
  type = map(object({
    service = string
    limit   = number
  }))
  description = "Optional per-service monthly budgets keyed by a short name. `service` is the Cost Explorer service name, e.g. \"Amazon Elastic Compute Cloud - Compute\". Alerts at 80% actual and 100% forecasted."
  default     = {}

  validation {
    condition     = alltrue([for k, v in var.service_budgets : can(regex("^[a-z0-9-]{1,40}$", k)) && v.limit > 0])
    error_message = "Keys must be lowercase letters, digits and hyphens; every limit must be greater than 0."
  }
}

# ---------------------------------------------------------------------------
# Cost Anomaly Detection
# ---------------------------------------------------------------------------
variable "enable_anomaly_detection" {
  type        = bool
  description = "Subscribe alert_emails to Cost Anomaly Detection (free)."
  default     = true
}

variable "create_anomaly_monitor" {
  type        = bool
  description = "Create an AWS-services anomaly monitor. Accounts allow only ONE such monitor and many already have \"Default-Services-Monitor\": then set false and pass existing_anomaly_monitor_arn."
  default     = true
}

variable "existing_anomaly_monitor_arn" {
  type        = string
  description = "ARN of an existing anomaly monitor to subscribe to (used when create_anomaly_monitor = false)."
  default     = null

  validation {
    condition     = var.existing_anomaly_monitor_arn == null || can(regex("^arn:aws[a-z-]*:ce::[0-9]{12}:anomalymonitor/", var.existing_anomaly_monitor_arn))
    error_message = "existing_anomaly_monitor_arn must be a Cost Explorer anomaly monitor ARN."
  }

  validation {
    condition     = !var.enable_anomaly_detection || var.create_anomaly_monitor || var.existing_anomaly_monitor_arn != null
    error_message = "Set existing_anomaly_monitor_arn when create_anomaly_monitor = false (or disable anomaly detection)."
  }
}

variable "anomaly_threshold_usd" {
  type        = number
  description = "Only alert on anomalies whose total cost impact is at least this many USD."
  default     = 5

  validation {
    condition     = var.anomaly_threshold_usd >= 0
    error_message = "anomaly_threshold_usd must be 0 or more."
  }
}

variable "anomaly_alert_frequency" {
  type        = string
  description = "How often anomaly alerts are emailed: DAILY or WEEKLY (IMMEDIATE requires an SNS topic)."
  default     = "DAILY"

  validation {
    condition     = contains(["DAILY", "WEEKLY"], var.anomaly_alert_frequency)
    error_message = "anomaly_alert_frequency must be DAILY or WEEKLY."
  }
}

# ---------------------------------------------------------------------------
# Cost allocation tags
# ---------------------------------------------------------------------------
variable "activate_cost_allocation_tags" {
  type        = bool
  description = "Activate user-defined cost allocation tags so costs can be grouped by them. Tags must already appear in billing data (up to 24h after first use)."
  default     = false
}

variable "cost_allocation_tag_keys" {
  type        = list(string)
  description = "Tag keys to activate as cost allocation tags."
  default     = ["Project", "Environment"]
}
