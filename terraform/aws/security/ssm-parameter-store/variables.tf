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
  description = "AWS region to create the parameters in."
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
# Parameters
# ---------------------------------------------------------------------------
variable "path_prefix" {
  type        = string
  description = "Hierarchy prefix for every parameter. Null = /<project>/<environment>."
  default     = null

  validation {
    condition     = var.path_prefix == null || can(regex("^/[a-zA-Z0-9_.-]+(/[a-zA-Z0-9_.-]+)*$", var.path_prefix))
    error_message = "path_prefix must start with / and must not end with /, e.g. /acme/dev."
  }
}

variable "parameters" {
  type = map(object({
    type            = optional(string, "String")
    value           = optional(string)
    values          = optional(list(string))
    description     = optional(string)
    tier            = optional(string, "Standard")
    allowed_pattern = optional(string)
    data_type       = optional(string, "text")
  }))
  description = "Non-secret parameters by key (the key becomes <path_prefix>/<key>, slashes allowed). type String uses value, type StringList uses values. Secrets go to secure_parameters."
  default = {
    "app/log-level" = {
      value       = "info"
      description = "Application log level."
    }
    "app/feature-flags" = {
      type        = "StringList"
      values      = ["new-checkout", "dark-mode"]
      description = "Enabled feature flags."
    }
  }

  validation {
    condition     = alltrue([for k, p in var.parameters : contains(["String", "StringList"], p.type)])
    error_message = "parameters type must be String or StringList (use secure_parameters for SecureString)."
  }

  validation {
    condition     = alltrue([for k, p in var.parameters : p.type == "String" ? p.value != null : (p.values != null && length((p.values == null ? [] : p.values)) > 0)])
    error_message = "String parameters need value; StringList parameters need a non-empty values list."
  }

  validation {
    condition     = alltrue([for k, p in var.parameters : p.type == "String" || alltrue([for v in(p.values == null ? [] : p.values) : !strcontains(v, ",")])])
    error_message = "StringList values must not contain commas (AWS stores the list comma-separated)."
  }

  validation {
    condition     = alltrue([for k, p in var.parameters : contains(["Standard", "Advanced", "Intelligent-Tiering"], p.tier)])
    error_message = "tier must be Standard, Advanced or Intelligent-Tiering."
  }

  validation {
    condition     = alltrue([for k, p in var.parameters : contains(["text", "aws:ec2:image", "aws:ssm:integration"], p.data_type)])
    error_message = "data_type must be text, aws:ec2:image or aws:ssm:integration."
  }

  validation {
    condition     = alltrue([for k in keys(var.parameters) : can(regex("^[a-zA-Z0-9_.-]+(/[a-zA-Z0-9_.-]+)*$", k))])
    error_message = "Parameter keys may contain letters, digits, _ . - and / (not at the start or end)."
  }
}

variable "secure_parameters" {
  type        = map(string)
  description = "Secret values stored as SecureString, by key (<path_prefix>/<key>). Pass them from a secure source (TF_VAR_secure_parameters, a CI secret), never commit them. Values end up in Terraform state: keep state encrypted. For generated passwords prefer security/secrets-manager."
  default     = {}
  sensitive   = true
}

variable "secure_parameters_tier" {
  type        = string
  description = "Tier for SecureString parameters: Standard (free, 4 KB) or Advanced (8 KB, $0.05 per parameter/month)."
  default     = "Standard"

  validation {
    condition     = contains(["Standard", "Advanced"], var.secure_parameters_tier)
    error_message = "secure_parameters_tier must be Standard or Advanced."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key ARN for SecureString parameters. Null = the AWS-managed alias/aws/ssm key. From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "create_read_policy" {
  type        = bool
  description = "Create an IAM managed policy that reads every parameter under path_prefix (and decrypts SecureStrings through SSM)."
  default     = true
}
