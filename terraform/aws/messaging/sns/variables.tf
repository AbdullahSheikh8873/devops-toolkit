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
  description = "AWS region to create the topic in."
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
# Topic
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Topic role, used in its name: <project>-<env>-<name>."
  default     = "alerts"

  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{1,40}$", var.name))
    error_message = "name must be 1-40 chars: letters, digits, _ and -."
  }
}

variable "display_name" {
  type        = string
  description = "Sender name shown in email notifications. Null = the topic name."
  default     = null
}

variable "kms_key_id" {
  type        = string
  description = "KMS key for encryption at rest: alias/aws/sns (AWS-managed, default), a customer-managed key ARN, or null (no encryption). AWS services such as EventBridge and CloudWatch alarms can only publish with a customer-managed key whose policy allows them. From security/kms: terraform output -raw key_arn"
  default     = "alias/aws/sns"
}

variable "publisher_service_principals" {
  type        = list(string)
  description = "AWS services allowed to publish to the topic from this account, e.g. [\"events.amazonaws.com\", \"cloudwatch.amazonaws.com\"]. Needs a customer-managed kms_key_id (or null)."
  default     = []

  validation {
    condition     = alltrue([for p in var.publisher_service_principals : endswith(p, ".amazonaws.com")])
    error_message = "publisher_service_principals must be service principals such as events.amazonaws.com."
  }
}

# ---------------------------------------------------------------------------
# Subscriptions
# ---------------------------------------------------------------------------
variable "email_subscriptions" {
  type        = list(string)
  description = "Email addresses to subscribe. Each recipient must click the confirmation link AWS sends."
  default     = []

  validation {
    condition     = alltrue([for e in var.email_subscriptions : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", e))])
    error_message = "email_subscriptions must contain valid email addresses."
  }
}

variable "sqs_subscriptions" {
  type = map(object({
    queue_arn            = string
    raw_message_delivery = optional(bool, false)
    filter_policy        = optional(string)
  }))
  description = "SQS queues to subscribe, by a short key. The queue policy must allow this topic (messaging/sqs: sns_topic_arns). filter_policy is a JSON string on message attributes."
  default     = {}

  validation {
    condition     = alltrue([for s in values(var.sqs_subscriptions) : can(regex("^arn:aws[a-z-]*:sqs:", s.queue_arn)) && (s.filter_policy == null || can(jsondecode(s.filter_policy)))])
    error_message = "Each SQS subscription needs an SQS queue ARN and, if set, a JSON filter_policy."
  }
}

variable "lambda_subscriptions" {
  type = map(object({
    function_arn  = string
    filter_policy = optional(string)
  }))
  description = "Lambda functions to subscribe, by a short key. The invoke permission for SNS is created here. filter_policy is a JSON string on message attributes."
  default     = {}

  validation {
    condition     = alltrue([for s in values(var.lambda_subscriptions) : can(regex("^arn:aws[a-z-]*:lambda:", s.function_arn)) && (s.filter_policy == null || can(jsondecode(s.filter_policy)))])
    error_message = "Each Lambda subscription needs a Lambda function ARN and, if set, a JSON filter_policy."
  }
}
