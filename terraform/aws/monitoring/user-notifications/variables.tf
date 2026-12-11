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
  description = "Region the provider calls. The User Notifications and contacts APIs are served from us-east-1; keep the default unless AWS documents otherwise."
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
# Hubs
# ---------------------------------------------------------------------------
variable "create_notification_hubs" {
  type        = bool
  description = "Create the notification hubs. Hubs are account-wide: set false if the account already has them (another stack or the console) and import or leave them alone."
  default     = true
}

variable "hub_regions" {
  type        = list(string)
  description = "Regions where notification data is stored and replicated (1-3). Event rules watch these regions unless they list their own."
  default     = ["us-east-1"]

  validation {
    condition     = length(var.hub_regions) >= 1 && length(var.hub_regions) <= 3
    error_message = "hub_regions must contain 1 to 3 regions."
  }

  validation {
    condition     = alltrue([for r in var.hub_regions : can(regex("^[a-z]{2}(-gov)?-[a-z]+-[0-9]$", r))])
    error_message = "hub_regions must be AWS region codes."
  }
}

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Notification configuration role, used in its name: <project>-<env>-<name>."
  default     = "alarms"

  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,40}$", var.name))
    error_message = "name must be 1-40 chars: letters, digits, _ and -."
  }
}

variable "description" {
  type        = string
  description = "Notification configuration description. Null = a generated one."
  default     = null
}

variable "aggregation_duration" {
  type        = string
  description = "Group similar events before notifying: NONE (send each), SHORT (5 minutes) or LONG (12 hours)."
  default     = "SHORT"

  validation {
    condition     = contains(["NONE", "SHORT", "LONG"], var.aggregation_duration)
    error_message = "aggregation_duration must be NONE, SHORT or LONG."
  }
}

variable "event_rules" {
  type = map(object({
    source        = string
    event_type    = string
    event_pattern = optional(string)
    regions       = optional(list(string))
  }))
  description = "Events that trigger a notification, by key. source and event_type are the EventBridge source and detail-type; event_pattern is a JSON EventBridge pattern for the rest of the event. regions default to hub_regions."
  default = {
    cloudwatch-alarms = {
      source        = "aws.cloudwatch"
      event_type    = "CloudWatch Alarm State Change"
      event_pattern = "{\"detail\":{\"state\":{\"value\":[\"ALARM\"]}}}"
    }
  }

  validation {
    condition     = length(var.event_rules) > 0
    error_message = "event_rules must contain at least one rule."
  }

  validation {
    condition     = alltrue([for r in values(var.event_rules) : startswith(r.source, "aws.") && (r.event_pattern == null || can(jsondecode(r.event_pattern)))])
    error_message = "Each event rule needs an aws.* source and, if set, a JSON event_pattern."
  }
}

# ---------------------------------------------------------------------------
# Delivery
# ---------------------------------------------------------------------------
variable "email_contacts" {
  type        = map(string)
  description = "Email contacts by short key, e.g. { oncall = \"oncall@example.com\" }. Each address receives a verification email and gets notifications only after clicking it."

  validation {
    condition     = length(var.email_contacts) > 0
    error_message = "email_contacts must contain at least one address."
  }

  validation {
    condition     = alltrue([for e in values(var.email_contacts) : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", e))])
    error_message = "email_contacts must contain valid email addresses."
  }

  validation {
    condition     = alltrue([for k in keys(var.email_contacts) : can(regex("^[A-Za-z0-9_-]{1,40}$", k))])
    error_message = "email_contacts keys must be 1-40 chars: letters, digits, _ and -."
  }
}
