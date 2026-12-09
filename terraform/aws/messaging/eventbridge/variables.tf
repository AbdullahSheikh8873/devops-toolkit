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
  description = "AWS region to create the event bus in."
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
# Event bus and rule
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Bus role, used in resource names: <project>-<env>-<name>."
  default     = "events"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,30}$", var.name))
    error_message = "name must be 1-31 chars: lowercase letters, digits and hyphens."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key for events on the bus, the archive and the schedule. Null = AWS-owned keys. The key policy must allow events.amazonaws.com (and scheduler.amazonaws.com). From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN (arn:aws:kms:...)."
  }
}

variable "event_pattern" {
  type        = string
  description = "JSON event pattern of the rule. Null = the example: source \"<project>.orders\" and detail-type \"OrderPlaced\"."
  default     = null

  validation {
    condition     = var.event_pattern == null || can(jsondecode(var.event_pattern))
    error_message = "event_pattern must be a JSON string."
  }
}

# ---------------------------------------------------------------------------
# Targets (null = not used)
# ---------------------------------------------------------------------------
variable "lambda_target_arn" {
  type        = string
  description = "Lambda function invoked by the rule (the invoke permission is created here). From compute/lambda: terraform output -raw function_arn"
  default     = null

  validation {
    condition     = var.lambda_target_arn == null || can(regex("^arn:aws[a-z-]*:lambda:", var.lambda_target_arn))
    error_message = "lambda_target_arn must be a Lambda function ARN."
  }
}

variable "sqs_target_arn" {
  type        = string
  description = "SQS queue receiving matched events. Its queue policy must allow the rule (messaging/sqs: eventbridge_rule_arns). From messaging/sqs: terraform output -raw queue_arn"
  default     = null

  validation {
    condition     = var.sqs_target_arn == null || can(regex("^arn:aws[a-z-]*:sqs:", var.sqs_target_arn))
    error_message = "sqs_target_arn must be an SQS queue ARN."
  }
}

variable "sns_target_arn" {
  type        = string
  description = "SNS topic receiving matched events. The topic must allow events.amazonaws.com and use a customer-managed key (messaging/sns: publisher_service_principals). From messaging/sns: terraform output -raw topic_arn"
  default     = null

  validation {
    condition     = var.sns_target_arn == null || can(regex("^arn:aws[a-z-]*:sns:", var.sns_target_arn))
    error_message = "sns_target_arn must be an SNS topic ARN."
  }
}

# ---------------------------------------------------------------------------
# Delivery retries and dead-letter queue
# ---------------------------------------------------------------------------
variable "enable_dlq" {
  type        = bool
  description = "Create an SQS dead-letter queue for events (and scheduled invocations) that cannot be delivered after all retries."
  default     = true
}

variable "maximum_event_age_in_seconds" {
  type        = number
  description = "Stop retrying an event after this many seconds."
  default     = 3600

  validation {
    condition     = var.maximum_event_age_in_seconds >= 60 && var.maximum_event_age_in_seconds <= 86400
    error_message = "maximum_event_age_in_seconds must be between 60 and 86400."
  }
}

variable "maximum_retry_attempts" {
  type        = number
  description = "Retries per event before it goes to the dead-letter queue."
  default     = 10

  validation {
    condition     = var.maximum_retry_attempts >= 0 && var.maximum_retry_attempts <= 185
    error_message = "maximum_retry_attempts must be between 0 and 185."
  }
}

# ---------------------------------------------------------------------------
# Scheduled invocation (EventBridge Scheduler)
# ---------------------------------------------------------------------------
variable "enable_schedule" {
  type        = bool
  description = "Create the EventBridge Scheduler example. It needs at least one target ARN."
  default     = true
}

variable "schedule" {
  type = object({
    expression = optional(string, "rate(1 hour)")
    timezone   = optional(string, "UTC")
    target     = optional(string)
    input      = optional(string)
  })
  description = "Schedule: rate(...), cron(...) or at(...) expression, IANA timezone, target (lambda, sqs or sns; null = the first one set, in that order) and JSON input (null = a sample payload)."
  default     = {}

  validation {
    condition     = can(regex("^(rate|cron|at)\\(.+\\)$", var.schedule.expression))
    error_message = "schedule.expression must be rate(...), cron(...) or at(...)."
  }

  validation {
    condition     = var.schedule.target == null || contains(["lambda", "sqs", "sns"], coalesce(var.schedule.target, "x"))
    error_message = "schedule.target must be null, lambda, sqs or sns."
  }

  validation {
    condition     = var.schedule.input == null || can(jsondecode(coalesce(var.schedule.input, "{}")))
    error_message = "schedule.input must be a JSON string."
  }
}

# ---------------------------------------------------------------------------
# Archive
# ---------------------------------------------------------------------------
variable "enable_archive" {
  type        = bool
  description = "Archive events from the bus so they can be replayed later."
  default     = false
}

variable "archive_retention_days" {
  type        = number
  description = "Days to keep archived events. 0 = forever."
  default     = 7

  validation {
    condition     = var.archive_retention_days >= 0
    error_message = "archive_retention_days must be >= 0."
  }
}
