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
  description = "AWS region of the API (same region as the Lambda function)."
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
# API and Lambda integration
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "API role, used in its name: <project>-<env>-<name>."
  default     = "api"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "name must be 1-20 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "lambda_function_arn" {
  type        = string
  description = "Lambda function that handles every route (proxy integration). From compute/lambda: terraform output -raw function_arn"

  validation {
    condition     = can(regex("^arn:aws[a-z-]*:lambda:[a-z0-9-]+:[0-9]{12}:function:", var.lambda_function_arn))
    error_message = "lambda_function_arn must be a Lambda function ARN."
  }
}

variable "routes" {
  type        = list(string)
  description = "Route keys sent to the Lambda function, e.g. [\"GET /\", \"ANY /items/{proxy+}\"]. \"$default\" catches every request."
  default     = ["$default"]

  validation {
    condition     = length(var.routes) > 0 && alltrue([for r in var.routes : r == "$default" || can(regex("^(ANY|GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS) /", r))])
    error_message = "routes must be \"$default\" or \"<METHOD> /path\" keys."
  }
}

variable "payload_format_version" {
  type        = string
  description = "Lambda event format: 2.0 (simpler, recommended for HTTP APIs) or 1.0 (REST API compatible)."
  default     = "2.0"

  validation {
    condition     = contains(["1.0", "2.0"], var.payload_format_version)
    error_message = "payload_format_version must be 1.0 or 2.0."
  }
}

variable "integration_timeout_milliseconds" {
  type        = number
  description = "How long API Gateway waits for the function (HTTP API maximum is 30 seconds)."
  default     = 30000

  validation {
    condition     = var.integration_timeout_milliseconds >= 50 && var.integration_timeout_milliseconds <= 30000
    error_message = "integration_timeout_milliseconds must be between 50 and 30000."
  }
}

# ---------------------------------------------------------------------------
# Authorization
# ---------------------------------------------------------------------------
variable "authorization_type" {
  type        = string
  description = "Route authorization: NONE (public), AWS_IAM (SigV4-signed callers) or JWT (OIDC/OAuth tokens, configure jwt_authorizer)."
  default     = "NONE"

  validation {
    condition     = contains(["NONE", "AWS_IAM", "JWT"], var.authorization_type)
    error_message = "authorization_type must be NONE, AWS_IAM or JWT."
  }
}

variable "jwt_authorizer" {
  type = object({
    issuer   = string
    audience = list(string)
  })
  description = "JWT authorizer settings when authorization_type = JWT, e.g. a Cognito user pool issuer (https://cognito-idp.<region>.amazonaws.com/<pool-id>) and app client IDs."
  default     = null

  validation {
    condition     = var.authorization_type != "JWT" || var.jwt_authorizer != null
    error_message = "jwt_authorizer is required when authorization_type = JWT."
  }

  validation {
    condition     = var.jwt_authorizer == null || startswith(try(var.jwt_authorizer.issuer, ""), "https://")
    error_message = "jwt_authorizer.issuer must be an https:// URL."
  }
}

# ---------------------------------------------------------------------------
# CORS and throttling
# ---------------------------------------------------------------------------
variable "cors" {
  type = object({
    allow_origins     = list(string)
    allow_methods     = optional(list(string), ["GET", "POST", "PUT", "DELETE", "OPTIONS"])
    allow_headers     = optional(list(string), ["content-type", "authorization"])
    expose_headers    = optional(list(string), [])
    allow_credentials = optional(bool, false)
    max_age           = optional(number, 300)
  })
  description = "CORS for browser clients on other origins. Null = no CORS headers. Avoid [\"*\"] origins with allow_credentials."
  default     = null

  validation {
    condition     = var.cors == null || !(try(var.cors.allow_credentials, false) && contains(try(var.cors.allow_origins, []), "*"))
    error_message = "CORS cannot combine allow_credentials = true with allow_origins = [\"*\"]."
  }
}

variable "throttling_rate_limit" {
  type        = number
  description = "Steady-state requests per second for the stage (protects the function and your bill)."
  default     = 50

  validation {
    condition     = var.throttling_rate_limit > 0
    error_message = "throttling_rate_limit must be > 0."
  }
}

variable "throttling_burst_limit" {
  type        = number
  description = "Maximum burst of concurrent requests for the stage."
  default     = 100

  validation {
    condition     = var.throttling_burst_limit > 0
    error_message = "throttling_burst_limit must be > 0."
  }
}

# ---------------------------------------------------------------------------
# Access logs
# ---------------------------------------------------------------------------
variable "log_retention_days" {
  type        = number
  description = "CloudWatch Logs retention for access logs, in days."
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a value CloudWatch Logs accepts (1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, ...)."
  }
}

variable "log_kms_key_arn" {
  type        = string
  description = "Optional KMS key ARN for the access log group. The key policy must allow the logs.<region>.amazonaws.com service."
  default     = null

  validation {
    condition     = var.log_kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.log_kms_key_arn))
    error_message = "log_kms_key_arn must be a KMS key ARN."
  }
}

# ---------------------------------------------------------------------------
# Optional custom domain
# ---------------------------------------------------------------------------
variable "custom_domain_name" {
  type        = string
  description = "Custom domain for the API, e.g. api.example.com. Null = only the execute-api URL."
  default     = null

  validation {
    condition     = var.custom_domain_name == null || can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$", var.custom_domain_name))
    error_message = "custom_domain_name must be a lowercase domain name without a trailing dot."
  }
}

variable "certificate_arn" {
  type        = string
  description = "ACM certificate for custom_domain_name, in the same region as the API. From networking/acm: terraform output -raw certificate_arn"
  default     = null

  validation {
    condition     = var.certificate_arn == null || can(regex("^arn:aws[a-z-]*:acm:", var.certificate_arn))
    error_message = "certificate_arn must be an ACM certificate ARN."
  }

  validation {
    condition     = var.custom_domain_name == null || var.certificate_arn != null
    error_message = "certificate_arn is required when custom_domain_name is set."
  }
}

variable "zone_id" {
  type        = string
  description = "Route 53 hosted zone in which to create the alias record for custom_domain_name. Null = create the DNS record yourself. From networking/route53: terraform output -raw zone_id"
  default     = null

  validation {
    condition     = var.zone_id == null || can(regex("^Z[0-9A-Z]+$", var.zone_id))
    error_message = "zone_id must be a Route 53 hosted zone ID (Z...)."
  }
}

variable "disable_execute_api_endpoint" {
  type        = bool
  description = "Turn off the default https://<id>.execute-api.<region>.amazonaws.com URL so clients must use the custom domain."
  default     = false
}
