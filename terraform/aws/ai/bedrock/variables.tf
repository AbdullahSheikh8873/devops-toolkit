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
  description = "AWS region where Bedrock is called. Model availability differs per region."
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
# Models and invoke role
# ---------------------------------------------------------------------------
variable "model_ids" {
  type        = list(string)
  description = "Model IDs the invoke policy allows: foundation model IDs (amazon.nova-lite-v1:0) or cross-region inference profile IDs (us.anthropic.claude-fable-5-2). The model must be enabled for the account in this region."
  default     = ["amazon.nova-lite-v1:0"]

  validation {
    condition     = length(var.model_ids) > 0 && alltrue([for id in var.model_ids : can(regex("^[a-z0-9-]+(\\.[A-Za-z0-9:._-]+)+$", id))])
    error_message = "model_ids needs at least one ID shaped like provider.model or geo.provider.model, e.g. amazon.nova-lite-v1:0."
  }
}

variable "create_role" {
  type        = bool
  description = "Create an IAM role with the invoke policy attached. Set false to attach the policy (output invoke_policy_arn) to an existing role."
  default     = true
}

variable "role_trusted_services" {
  type        = list(string)
  description = "AWS service principals that may assume the invoke role, e.g. lambda.amazonaws.com or ecs-tasks.amazonaws.com."
  default     = ["lambda.amazonaws.com"]

  validation {
    condition     = alltrue([for s in var.role_trusted_services : endswith(s, ".amazonaws.com")])
    error_message = "role_trusted_services must be service principals ending in .amazonaws.com."
  }
}

variable "role_trusted_principal_arns" {
  type        = list(string)
  description = "IAM role or user ARNs that may assume the invoke role (for example an SSO role to run scripts/invoke.py)."
  default     = []

  validation {
    condition     = alltrue([for a in var.role_trusted_principal_arns : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:(role|user)/.+$", a))])
    error_message = "role_trusted_principal_arns must be IAM role or user ARNs."
  }
}

variable "enforce_guardrail" {
  type        = bool
  description = "Deny model calls that do not pass this guardrail version (bedrock:GuardrailIdentifier condition). Recommended for production."
  default     = false
}

# ---------------------------------------------------------------------------
# Guardrail
# ---------------------------------------------------------------------------
variable "blocked_input_message" {
  type        = string
  description = "Message returned instead of calling the model when the guardrail blocks the prompt."
  default     = "Sorry, I can't help with that request."
}

variable "blocked_output_message" {
  type        = string
  description = "Message returned instead of the model answer when the guardrail blocks the response."
  default     = "Sorry, the response was blocked by our content policy."
}

variable "guardrail_kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key ARN to encrypt the guardrail. Null uses an AWS-owned key."
  default     = null
}

variable "content_filters" {
  type = map(object({
    input_strength  = string
    output_strength = string
  }))
  description = "Content filters by category (SEXUAL, VIOLENCE, HATE, INSULTS, MISCONDUCT, PROMPT_ATTACK) with strength NONE, LOW, MEDIUM or HIGH. PROMPT_ATTACK output_strength must be NONE."
  default = {
    SEXUAL        = { input_strength = "HIGH", output_strength = "HIGH" }
    VIOLENCE      = { input_strength = "HIGH", output_strength = "HIGH" }
    HATE          = { input_strength = "HIGH", output_strength = "HIGH" }
    INSULTS       = { input_strength = "HIGH", output_strength = "HIGH" }
    MISCONDUCT    = { input_strength = "HIGH", output_strength = "HIGH" }
    PROMPT_ATTACK = { input_strength = "HIGH", output_strength = "NONE" }
  }

  validation {
    condition = length(var.content_filters) > 0 && alltrue([
      for k, v in var.content_filters :
      contains(["SEXUAL", "VIOLENCE", "HATE", "INSULTS", "MISCONDUCT", "PROMPT_ATTACK"], k) &&
      contains(["NONE", "LOW", "MEDIUM", "HIGH"], v.input_strength) &&
      contains(["NONE", "LOW", "MEDIUM", "HIGH"], v.output_strength)
    ])
    error_message = "content_filters keys must be SEXUAL, VIOLENCE, HATE, INSULTS, MISCONDUCT or PROMPT_ATTACK, strengths NONE, LOW, MEDIUM or HIGH."
  }

  validation {
    condition     = try(var.content_filters["PROMPT_ATTACK"].output_strength, "NONE") == "NONE"
    error_message = "PROMPT_ATTACK only applies to input: its output_strength must be NONE."
  }
}

variable "denied_topics" {
  type = map(object({
    definition = string
    examples   = optional(list(string), [])
  }))
  description = "Topics the guardrail refuses, keyed by topic name. definition is up to 200 chars, up to 5 example prompts."
  default = {
    investment-advice = {
      definition = "Recommendations or guidance about buying, selling or holding specific stocks, bonds, funds, cryptocurrencies or other investments."
      examples = [
        "Which stocks should I buy this week?",
        "Should I move my savings into bitcoin?",
      ]
    }
  }

  validation {
    condition = alltrue([
      for k, v in var.denied_topics :
      can(regex("^[A-Za-z0-9_ !?.-]{1,100}$", k)) && length(v.definition) <= 200 && length(v.examples) <= 5
    ])
    error_message = "denied_topics: names up to 100 chars (letters, digits, space, _ - ! ? .), definition up to 200 chars, at most 5 examples."
  }
}

variable "pii_entities" {
  type        = map(string)
  description = "PII entity types (EMAIL, PHONE, NAME, US_SOCIAL_SECURITY_NUMBER, CREDIT_DEBIT_CARD_NUMBER, ...) mapped to ANONYMIZE (mask in the output) or BLOCK."
  default = {
    EMAIL                     = "ANONYMIZE"
    PHONE                     = "ANONYMIZE"
    US_SOCIAL_SECURITY_NUMBER = "BLOCK"
    CREDIT_DEBIT_CARD_NUMBER  = "BLOCK"
  }

  validation {
    condition     = alltrue([for v in values(var.pii_entities) : contains(["ANONYMIZE", "BLOCK", "NONE"], v)])
    error_message = "pii_entities values must be ANONYMIZE, BLOCK or NONE."
  }
}

variable "regex_filters" {
  type = map(object({
    pattern     = string
    action      = optional(string, "ANONYMIZE")
    description = optional(string)
  }))
  description = "Custom sensitive-data patterns, keyed by name. Example: internal employee IDs."
  default = {
    employee-id = {
      pattern     = "EMP-[0-9]{6}"
      description = "Internal employee ID"
    }
  }

  validation {
    condition     = alltrue([for v in values(var.regex_filters) : contains(["ANONYMIZE", "BLOCK", "NONE"], v.action)])
    error_message = "regex_filters action must be ANONYMIZE, BLOCK or NONE."
  }
}

variable "enable_profanity_filter" {
  type        = bool
  description = "Block the AWS-managed profanity word list."
  default     = true
}

variable "blocked_words" {
  type        = list(string)
  description = "Custom words or phrases to block (for example competitor or internal project code names)."
  default     = []
}

# ---------------------------------------------------------------------------
# Invocation logging
# ---------------------------------------------------------------------------
variable "enable_invocation_logging" {
  type        = bool
  description = "Log every model invocation (prompts and responses) to S3 and CloudWatch Logs. Account-wide setting for this region: only one stack per account/region may manage it."
  default     = true
}

variable "log_image_data" {
  type        = bool
  description = "Also log image inputs and outputs (larger, more storage cost)."
  default     = false
}

variable "log_retention_days" {
  type        = number
  description = "Retention of the invocation log group in days."
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a value CloudWatch Logs accepts (1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, ...)."
  }
}

variable "log_kms_key_arn" {
  type        = string
  description = "KMS key ARN for the invocation log group. The key policy must allow logs.<region>.amazonaws.com (see security/kms). Null uses the default encryption."
  default     = null
}

variable "invocation_log_expiration_days" {
  type        = number
  description = "Days before invocation logs in S3 are deleted."
  default     = 90

  validation {
    condition     = var.invocation_log_expiration_days >= 1
    error_message = "invocation_log_expiration_days must be at least 1."
  }
}

variable "force_destroy" {
  type        = bool
  description = "Allow terraform destroy to delete the log bucket even when it still holds logs."
  default     = true
}
