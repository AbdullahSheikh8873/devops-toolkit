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
  description = "Region of the certificate: the region of the ALB/NLB/API Gateway that uses it. Certificates for CloudFront must be in us-east-1."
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
# Certificate
# ---------------------------------------------------------------------------
variable "domain_name" {
  type        = string
  description = "Primary domain of the certificate, e.g. example.com or *.example.com."

  validation {
    condition     = can(regex("^(\\*\\.)?([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$", var.domain_name))
    error_message = "domain_name must be a lowercase domain name, optionally starting with *. (no trailing dot)."
  }
}

variable "subject_alternative_names" {
  type        = list(string)
  description = "Additional names on the certificate, e.g. [\"www.example.com\", \"*.example.com\"]. All must be in zone_id (or its subdomains)."
  default     = []

  validation {
    condition     = alltrue([for n in var.subject_alternative_names : can(regex("^(\\*\\.)?([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$", n))])
    error_message = "Every subject alternative name must be a lowercase domain name, optionally starting with *."
  }
}

variable "zone_id" {
  type        = string
  description = "Route 53 public hosted zone that receives the DNS validation records. From networking/route53: terraform output -raw zone_id"

  validation {
    condition     = can(regex("^Z[0-9A-Z]+$", var.zone_id))
    error_message = "zone_id must be a Route 53 hosted zone ID (Z...)."
  }
}

variable "key_algorithm" {
  type        = string
  description = "Key algorithm. RSA_2048 works everywhere; EC_prime256v1 is faster and supported by ALB, NLB, CloudFront and API Gateway."
  default     = "RSA_2048"

  validation {
    condition     = contains(["RSA_2048", "EC_prime256v1", "EC_secp384r1"], var.key_algorithm)
    error_message = "key_algorithm must be RSA_2048, EC_prime256v1 or EC_secp384r1."
  }
}

variable "wait_for_validation" {
  type        = bool
  description = "Make apply wait until the certificate is ISSUED, so folders using it can be applied right after."
  default     = true
}
