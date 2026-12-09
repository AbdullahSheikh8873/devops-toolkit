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
  description = "AWS region of the origin S3 bucket. CloudFront itself is global."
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
# Origin bucket
# ---------------------------------------------------------------------------
variable "bucket_name" {
  type        = string
  description = "Name of the private origin bucket. Null = <project>-<env>-site-<random suffix>."
  default     = null

  validation {
    condition     = var.bucket_name == null || can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be a valid S3 bucket name (3-63 lowercase letters, digits, dots, hyphens)."
  }
}

variable "force_destroy" {
  type        = bool
  description = "Let terraform destroy delete the bucket with all objects and versions. Set false in production."
  default     = true
}

variable "kms_key_arn" {
  type        = string
  description = "Optional customer-managed KMS key for the bucket (SSE-KMS). Null = SSE-S3. The key policy must let cloudfront.amazonaws.com decrypt for this distribution."
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "noncurrent_version_expiration_days" {
  type        = number
  description = "Days to keep overwritten/deleted object versions (rollback window for site deploys)."
  default     = 30

  validation {
    condition     = var.noncurrent_version_expiration_days >= 1
    error_message = "noncurrent_version_expiration_days must be >= 1."
  }
}

variable "upload_sample_index" {
  type        = bool
  description = "Upload site/index.html so the distribution serves a page right away. Turn off once you deploy your own content (aws s3 sync)."
  default     = true
}

# ---------------------------------------------------------------------------
# Distribution
# ---------------------------------------------------------------------------
variable "price_class" {
  type        = string
  description = "Edge locations used: PriceClass_100 (North America, Europe; cheapest), PriceClass_200, PriceClass_All."
  default     = "PriceClass_100"

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.price_class)
    error_message = "price_class must be PriceClass_100, PriceClass_200 or PriceClass_All."
  }
}

variable "default_root_object" {
  type        = string
  description = "Object returned for requests to /."
  default     = "index.html"
}

variable "spa_mode" {
  type        = bool
  description = "Single-page app: return /index.html with status 200 for 403/404 so client-side routes work."
  default     = false
}

variable "aliases" {
  type        = list(string)
  description = "Custom domain names (CNAMEs) such as [\"www.example.com\"]. Requires acm_certificate_arn covering them."
  default     = []

  validation {
    condition     = length(var.aliases) == 0 || var.acm_certificate_arn != null
    error_message = "aliases need acm_certificate_arn."
  }
}

variable "acm_certificate_arn" {
  type        = string
  description = "ACM certificate in us-east-1 for the aliases. From networking/acm (region = us-east-1): terraform output -raw certificate_arn"
  default     = null

  validation {
    condition     = var.acm_certificate_arn == null || can(regex("^arn:aws[a-z-]*:acm:us-east-1:", var.acm_certificate_arn))
    error_message = "acm_certificate_arn must be an ACM certificate ARN in us-east-1 (CloudFront only accepts us-east-1 certificates)."
  }
}

variable "minimum_protocol_version" {
  type        = string
  description = "Minimum TLS version for viewers when a custom certificate is used."
  default     = "TLSv1.2_2021"

  validation {
    condition     = can(regex("^TLSv1\\.[23]_20[0-9]{2}$", var.minimum_protocol_version))
    error_message = "minimum_protocol_version must be a TLS 1.2+ CloudFront security policy, e.g. TLSv1.2_2021."
  }
}

variable "web_acl_arn" {
  type        = string
  description = "WAFv2 web ACL ARN with scope CLOUDFRONT (created in us-east-1), e.g. from security/waf. Null = no WAF."
  default     = null

  validation {
    condition     = var.web_acl_arn == null || can(regex("^arn:aws[a-z-]*:wafv2:us-east-1:[0-9]{12}:global/webacl/", var.web_acl_arn))
    error_message = "web_acl_arn must be a global (CLOUDFRONT scope) WAFv2 web ACL ARN."
  }
}

variable "geo_restriction" {
  type = object({
    type      = optional(string, "none")
    locations = optional(list(string), [])
  })
  description = "Country restriction: type none, whitelist or blacklist with ISO 3166-1 alpha-2 codes."
  default     = {}

  validation {
    condition     = contains(["none", "whitelist", "blacklist"], var.geo_restriction.type) && (var.geo_restriction.type == "none" || length(var.geo_restriction.locations) > 0)
    error_message = "geo_restriction.type must be none, whitelist or blacklist (the last two need locations)."
  }
}

variable "hsts_preload" {
  type        = bool
  description = "Add the preload directive to HSTS. Only for a domain (and all its subdomains) that will be HTTPS-only for good: once submitted to hstspreload.org, removal takes months."
  default     = false
}

variable "content_security_policy" {
  type        = string
  description = "Content-Security-Policy header sent with every response. Null = no CSP header. Loosen it if your site loads scripts or fonts from other origins."
  default     = "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; object-src 'none'; frame-ancestors 'none'; base-uri 'self'"
}
