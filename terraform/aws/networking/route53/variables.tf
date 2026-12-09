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
  description = "AWS region of the provider. Route 53 is global; this only sets the API endpoint region."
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
# Hosted zone
# ---------------------------------------------------------------------------
variable "domain_name" {
  type        = string
  description = "Domain of the public hosted zone, e.g. example.com or dev.example.com (no trailing dot)."

  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$", var.domain_name))
    error_message = "domain_name must be a lowercase domain name such as example.com, without a trailing dot."
  }
}

variable "create_zone" {
  type        = bool
  description = "Create the public hosted zone. False = use the existing public zone named domain_name (e.g. the one Route 53 created when you registered the domain)."
  default     = true
}

variable "force_destroy" {
  type        = bool
  description = "Let terraform destroy delete the zone even if it holds records created outside this folder (e.g. ACM validation records). Only applies to a zone this folder created."
  default     = false
}

# ---------------------------------------------------------------------------
# Records
# ---------------------------------------------------------------------------
variable "alias_records" {
  type = map(object({
    name                   = string
    type                   = optional(string, "A")
    dns_name               = string
    zone_id                = string
    evaluate_target_health = optional(bool, true)
  }))
  description = "Alias records to AWS endpoints. name is relative to the zone (\"\" = apex, \"www\" = www.<domain>). ALB: dns_name/zone_id = alb_dns_name/alb_zone_id outputs of networking/alb. CloudFront: its domain name and zone ID Z2FDTNDATAQYW2."
  default     = {}

  validation {
    condition     = alltrue([for r in values(var.alias_records) : contains(["A", "AAAA"], r.type)])
    error_message = "alias_records type must be A or AAAA."
  }
}

variable "records" {
  type = map(object({
    name    = string
    type    = string
    ttl     = optional(number, 300)
    records = list(string)
  }))
  description = "Standard records (CNAME, TXT, MX, A ...). name is relative to the zone (\"\" = apex). TXT values longer than 255 chars must be split into quoted chunks."
  default     = {}

  validation {
    condition     = alltrue([for r in values(var.records) : contains(["A", "AAAA", "CAA", "CNAME", "MX", "SRV", "TXT"], r.type) && length(r.records) > 0])
    error_message = "records type must be A, AAAA, CAA, CNAME, MX, SRV or TXT, with at least one value."
  }

  validation {
    condition     = alltrue([for r in values(var.records) : r.type != "CNAME" || (r.name != "" && length(r.records) == 1)])
    error_message = "A CNAME cannot be at the zone apex (use an alias record) and takes exactly one value."
  }
}

# ---------------------------------------------------------------------------
# Health checks
# ---------------------------------------------------------------------------
variable "health_checks" {
  type = map(object({
    fqdn              = string
    type              = optional(string, "HTTPS")
    port              = optional(number)
    resource_path     = optional(string, "/")
    failure_threshold = optional(number, 3)
    request_interval  = optional(number, 30)
  }))
  description = "Endpoint health checks (~$0.50-0.75/month each). Use their IDs for failover routing or CloudWatch alarms."
  default     = {}

  validation {
    condition     = alltrue([for h in values(var.health_checks) : contains(["HTTP", "HTTPS", "HTTP_STR_MATCH", "HTTPS_STR_MATCH", "TCP"], h.type) && contains([10, 30], h.request_interval)])
    error_message = "health_checks type must be HTTP, HTTPS, HTTP_STR_MATCH, HTTPS_STR_MATCH or TCP, and request_interval 10 or 30."
  }
}
