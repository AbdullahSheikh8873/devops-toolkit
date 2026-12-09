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
  description = "AWS region to create the queues in."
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
# Queue
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Queue role, used in its name: <project>-<env>-<name> (+ -dlq, + .fifo)."
  default     = "jobs"

  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{1,40}$", var.name))
    error_message = "name must be 1-40 chars: letters, digits, _ and -."
  }
}

variable "fifo_queue" {
  type        = bool
  description = "FIFO queue (exactly-once processing, strict order per message group) instead of a standard queue. Changing it replaces both queues."
  default     = false
}

variable "content_based_deduplication" {
  type        = bool
  description = "FIFO only: deduplicate by a SHA-256 of the body, so senders need no MessageDeduplicationId."
  default     = false
}

variable "visibility_timeout_seconds" {
  type        = number
  description = "How long a received message stays hidden from other consumers. Set it to at least 6x the consumer's processing time (6x the Lambda timeout for Lambda consumers)."
  default     = 30

  validation {
    condition     = var.visibility_timeout_seconds >= 0 && var.visibility_timeout_seconds <= 43200
    error_message = "visibility_timeout_seconds must be between 0 and 43200 (12 hours)."
  }
}

variable "message_retention_seconds" {
  type        = number
  description = "How long the main queue keeps a message (default 4 days)."
  default     = 345600

  validation {
    condition     = var.message_retention_seconds >= 60 && var.message_retention_seconds <= 1209600
    error_message = "message_retention_seconds must be between 60 and 1209600 (14 days)."
  }
}

variable "receive_wait_time_seconds" {
  type        = number
  description = "Long polling: how long ReceiveMessage waits for a message. 20 cuts empty receives (and cost)."
  default     = 20

  validation {
    condition     = var.receive_wait_time_seconds >= 0 && var.receive_wait_time_seconds <= 20
    error_message = "receive_wait_time_seconds must be between 0 and 20."
  }
}

variable "delay_seconds" {
  type        = number
  description = "Delay before a new message becomes visible."
  default     = 0

  validation {
    condition     = var.delay_seconds >= 0 && var.delay_seconds <= 900
    error_message = "delay_seconds must be between 0 and 900."
  }
}

# ---------------------------------------------------------------------------
# Dead-letter queue
# ---------------------------------------------------------------------------
variable "max_receive_count" {
  type        = number
  description = "Receives before a message moves to the dead-letter queue."
  default     = 5

  validation {
    condition     = var.max_receive_count >= 1 && var.max_receive_count <= 1000
    error_message = "max_receive_count must be between 1 and 1000."
  }
}

variable "dlq_message_retention_seconds" {
  type        = number
  description = "How long the dead-letter queue keeps a message (default and maximum 14 days). Keep it longer than message_retention_seconds: the original enqueue time is kept on standard queues."
  default     = 1209600

  validation {
    condition     = var.dlq_message_retention_seconds >= 60 && var.dlq_message_retention_seconds <= 1209600
    error_message = "dlq_message_retention_seconds must be between 60 and 1209600 (14 days)."
  }
}

# ---------------------------------------------------------------------------
# Encryption
# ---------------------------------------------------------------------------
variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key (SSE-KMS). Null = SSE-SQS (SQS-managed keys, free). Senders like SNS / EventBridge then need kms:GenerateDataKey and kms:Decrypt in the key policy. From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN (arn:aws:kms:...)."
  }
}

variable "kms_data_key_reuse_period_seconds" {
  type        = number
  description = "SSE-KMS only: how long SQS reuses a data key before calling KMS again (longer = fewer KMS requests)."
  default     = 300

  validation {
    condition     = var.kms_data_key_reuse_period_seconds >= 60 && var.kms_data_key_reuse_period_seconds <= 86400
    error_message = "kms_data_key_reuse_period_seconds must be between 60 and 86400."
  }
}

# ---------------------------------------------------------------------------
# Senders allowed by the queue policy
# ---------------------------------------------------------------------------
variable "sns_topic_arns" {
  type        = list(string)
  description = "SNS topics allowed to send to the main queue (for SNS -> SQS fan-out). From messaging/sns: terraform output -raw topic_arn"
  default     = []

  validation {
    condition     = alltrue([for arn in var.sns_topic_arns : can(regex("^arn:aws[a-z-]*:sns:", arn))])
    error_message = "sns_topic_arns must contain SNS topic ARNs."
  }
}

variable "eventbridge_rule_arns" {
  type        = list(string)
  description = "EventBridge rules allowed to send to the main queue. From messaging/eventbridge: terraform output -raw rule_arn"
  default     = []

  validation {
    condition     = alltrue([for arn in var.eventbridge_rule_arns : can(regex("^arn:aws[a-z-]*:events:", arn))])
    error_message = "eventbridge_rule_arns must contain EventBridge rule ARNs."
  }
}
