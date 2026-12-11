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
  description = "AWS region. REGIONAL ACLs must be in the region of the protected resource; CLOUDFRONT ACLs must be in us-east-1."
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
# Web ACL
# ---------------------------------------------------------------------------
variable "scope" {
  type        = string
  description = "REGIONAL (ALB, API Gateway REST API, AppSync, Cognito) or CLOUDFRONT (needs region = us-east-1)."
  default     = "REGIONAL"

  validation {
    condition     = contains(["REGIONAL", "CLOUDFRONT"], var.scope)
    error_message = "scope must be REGIONAL or CLOUDFRONT."
  }

  validation {
    condition     = var.scope == "REGIONAL" || var.region == "us-east-1"
    error_message = "CLOUDFRONT web ACLs must be created in us-east-1."
  }
}

variable "managed_rule_groups" {
  type = map(object({
    name           = string
    priority       = number
    vendor_name    = optional(string, "AWS")
    version        = optional(string)
    count_only     = optional(bool, false)
    rules_to_count = optional(list(string), [])
  }))
  description = "Managed rule groups by rule name. count_only = true only counts matches (use it for a first rollout); rules_to_count switches single rules of a group to count. Priorities must be unique and above 1 (0 = IP block list, 1 = rate limit)."
  default = {
    "aws-ip-reputation" = {
      name     = "AWSManagedRulesAmazonIpReputationList"
      priority = 10
    }
    "aws-common" = {
      name     = "AWSManagedRulesCommonRuleSet"
      priority = 20
    }
    "aws-known-bad-inputs" = {
      name     = "AWSManagedRulesKnownBadInputsRuleSet"
      priority = 30
    }
    "aws-sqli" = {
      name     = "AWSManagedRulesSQLiRuleSet"
      priority = 40
    }
  }

  validation {
    condition     = alltrue([for g in values(var.managed_rule_groups) : g.priority > 1])
    error_message = "Managed rule group priorities must be greater than 1 (0 and 1 are reserved)."
  }

  validation {
    condition     = length(distinct([for g in values(var.managed_rule_groups) : g.priority])) == length(var.managed_rule_groups)
    error_message = "Managed rule group priorities must be unique."
  }

  validation {
    condition     = alltrue([for k in keys(var.managed_rule_groups) : can(regex("^[a-zA-Z0-9_-]{1,128}$", k))])
    error_message = "Rule names (map keys) may contain letters, digits, _ and -."
  }
}

variable "rate_limit" {
  type        = number
  description = "Maximum requests per client IP within rate_limit_window_sec before the rate rule acts."
  default     = 2000

  validation {
    condition     = var.rate_limit >= 10 && var.rate_limit <= 2000000000
    error_message = "rate_limit must be between 10 and 2,000,000,000."
  }
}

variable "rate_limit_window_sec" {
  type        = number
  description = "Rate evaluation window in seconds: 60, 120, 300 or 600."
  default     = 300

  validation {
    condition     = contains([60, 120, 300, 600], var.rate_limit_window_sec)
    error_message = "rate_limit_window_sec must be 60, 120, 300 or 600."
  }
}

variable "rate_limit_action" {
  type        = string
  description = "What the rate rule does: block, or count (observe only)."
  default     = "block"

  validation {
    condition     = contains(["block", "count"], var.rate_limit_action)
    error_message = "rate_limit_action must be block or count."
  }
}

variable "blocked_ip_cidrs" {
  type        = list(string)
  description = "IPv4 CIDRs blocked before every other rule, e.g. [\"203.0.113.0/24\"]. Empty = no IP set."
  default     = []

  validation {
    condition     = alltrue([for c in var.blocked_ip_cidrs : can(cidrhost(c, 0)) && strcontains(c, "/") && !strcontains(c, ":")])
    error_message = "blocked_ip_cidrs must be IPv4 CIDRs such as 203.0.113.0/24."
  }
}

# ---------------------------------------------------------------------------
# Associations
# ---------------------------------------------------------------------------
variable "associated_resource_arns" {
  type        = list(string)
  description = "REGIONAL only: ARNs to protect: ALBs (networking/alb alb_arn), API Gateway REST API stages, AppSync APIs, Cognito user pools. HTTP APIs (API Gateway v2, networking/api-gateway) cannot be associated with WAF. For CloudFront pass web_acl_arn to networking/cloudfront instead."
  default     = []

  validation {
    condition     = alltrue([for a in var.associated_resource_arns : can(regex("^arn:aws[a-z-]*:(elasticloadbalancing|apigateway|appsync|cognito-idp|apprunner|ec2|amplify):", a))])
    error_message = "associated_resource_arns must be ALB, API Gateway stage, AppSync, Cognito, App Runner, Verified Access or Amplify ARNs."
  }

  validation {
    condition     = var.scope == "REGIONAL" || length(var.associated_resource_arns) == 0
    error_message = "CLOUDFRONT web ACLs are attached on the distribution (web_acl_arn), not through associated_resource_arns."
  }
}

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
variable "enable_logging" {
  type        = bool
  description = "Send WAF logs to the CloudWatch log group aws-waf-logs-<project>-<env>."
  default     = true
}

variable "log_only_blocked_and_counted" {
  type        = bool
  description = "Keep only BLOCK and COUNT requests in the logs (much cheaper on busy sites). false = log every request."
  default     = true
}

variable "log_retention_days" {
  type        = number
  description = "Log retention in days."
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a CloudWatch Logs retention value (1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, ...)."
  }
}

variable "log_kms_key_arn" {
  type        = string
  description = "KMS key ARN for the log group. Its policy must allow logs.<region>.amazonaws.com (security/kms service_principals). Null = AWS-owned key."
  default     = null

  validation {
    condition     = var.log_kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.log_kms_key_arn))
    error_message = "log_kms_key_arn must be a KMS key ARN."
  }
}
