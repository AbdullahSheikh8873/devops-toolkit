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
  description = "AWS region to deploy the load balancer into."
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
# Network (from foundation/vpc and foundation/security-groups)
# ---------------------------------------------------------------------------
variable "vpc_id" {
  type        = string
  description = "VPC of the target group. From foundation/vpc: terraform output -raw vpc_id"

  validation {
    condition     = can(regex("^vpc-[0-9a-f]+$", var.vpc_id))
    error_message = "vpc_id must be a VPC ID (vpc-...)."
  }
}

variable "subnet_ids" {
  type        = list(string)
  description = "Subnets in at least two AZs: public subnets for an internet-facing ALB, private ones for an internal ALB. From foundation/vpc: terraform output -json public_subnet_ids"

  validation {
    condition     = length(var.subnet_ids) >= 2 && alltrue([for id in var.subnet_ids : can(regex("^subnet-[0-9a-f]+$", id))])
    error_message = "subnet_ids must contain at least two subnet IDs (subnet-...) in different AZs."
  }
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups of the ALB (80/443 in, target port out). From foundation/security-groups: terraform output -raw alb_security_group_id"

  validation {
    condition     = length(var.security_group_ids) > 0 && alltrue([for id in var.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))])
    error_message = "security_group_ids must contain at least one security group ID (sg-...)."
  }
}

variable "internal" {
  type        = bool
  description = "Internal ALB (private IPs only) instead of internet-facing."
  default     = false
}

# ---------------------------------------------------------------------------
# Load balancer
# ---------------------------------------------------------------------------
variable "enable_deletion_protection" {
  type        = bool
  description = "Block deletion of the ALB. Off for easy cleanup; turn on for production."
  default     = false
}

variable "idle_timeout" {
  type        = number
  description = "Seconds a connection may stay idle."
  default     = 60

  validation {
    condition     = var.idle_timeout >= 1 && var.idle_timeout <= 4000
    error_message = "idle_timeout must be between 1 and 4000 seconds."
  }
}

# ---------------------------------------------------------------------------
# TLS
# ---------------------------------------------------------------------------
variable "certificate_arn" {
  type        = string
  description = "ACM certificate ARN for the HTTPS listener. Set = HTTPS on 443 and HTTP redirects to it; null = HTTP only. From networking/acm: terraform output -raw certificate_arn"
  default     = null

  validation {
    condition     = var.certificate_arn == null || can(regex("^arn:aws[a-z-]*:acm:", var.certificate_arn))
    error_message = "certificate_arn must be an ACM certificate ARN."
  }
}

variable "additional_certificate_arns" {
  type        = list(string)
  description = "Extra ACM certificates on the HTTPS listener (served by SNI)."
  default     = []

  validation {
    condition     = alltrue([for arn in var.additional_certificate_arns : can(regex("^arn:aws[a-z-]*:acm:", arn))])
    error_message = "additional_certificate_arns must contain ACM certificate ARNs."
  }
}

variable "ssl_policy" {
  type        = string
  description = "TLS security policy of the HTTPS listener. The default allows TLS 1.2 and 1.3 with forward-secret ciphers only."
  default     = "ELBSecurityPolicy-TLS13-1-2-Res-2021-06"

  validation {
    condition     = startswith(var.ssl_policy, "ELBSecurityPolicy-TLS13-") || startswith(var.ssl_policy, "ELBSecurityPolicy-FS-1-2-")
    error_message = "ssl_policy must be a TLS 1.2+ policy (ELBSecurityPolicy-TLS13-* or ELBSecurityPolicy-FS-1-2-*)."
  }
}

# ---------------------------------------------------------------------------
# Target group
# ---------------------------------------------------------------------------
variable "target_type" {
  type        = string
  description = "instance for EC2 / Auto Scaling groups, ip for ECS Fargate tasks and EKS pods."
  default     = "instance"

  validation {
    condition     = contains(["instance", "ip"], var.target_type)
    error_message = "target_type must be instance or ip."
  }
}

variable "target_port" {
  type        = number
  description = "Port the targets listen on."
  default     = 80

  validation {
    condition     = var.target_port >= 1 && var.target_port <= 65535
    error_message = "target_port must be between 1 and 65535."
  }
}

variable "target_protocol" {
  type        = string
  description = "Protocol from the ALB to the targets. HTTP is usual (TLS ends at the ALB, inside the VPC); HTTPS for end-to-end encryption."
  default     = "HTTP"

  validation {
    condition     = contains(["HTTP", "HTTPS"], var.target_protocol)
    error_message = "target_protocol must be HTTP or HTTPS."
  }
}

variable "health_check" {
  type = object({
    path                = optional(string, "/")
    matcher             = optional(string, "200-399")
    interval            = optional(number, 30)
    timeout             = optional(number, 5)
    healthy_threshold   = optional(number, 3)
    unhealthy_threshold = optional(number, 3)
  })
  description = "Target group health check (HTTP on the traffic port)."
  default     = {}

  validation {
    condition     = startswith(var.health_check.path, "/") && var.health_check.timeout < var.health_check.interval
    error_message = "health_check.path must start with / and timeout must be shorter than interval."
  }
}

variable "deregistration_delay" {
  type        = number
  description = "Seconds to drain in-flight requests from a target before removing it (AWS default is 300)."
  default     = 60

  validation {
    condition     = var.deregistration_delay >= 0 && var.deregistration_delay <= 3600
    error_message = "deregistration_delay must be between 0 and 3600 seconds."
  }
}

# ---------------------------------------------------------------------------
# Listener rules (example: path/host routing and fixed responses)
# ---------------------------------------------------------------------------
variable "listener_rules" {
  type = map(object({
    priority      = number
    path_patterns = optional(list(string), [])
    host_headers  = optional(list(string), [])
    fixed_response = optional(object({
      status_code  = number
      content_type = optional(string, "text/plain")
      message_body = optional(string, "")
    }))
  }))
  description = "Extra rules on the main listener (HTTPS when certificate_arn is set, else HTTP). A rule forwards to the target group unless fixed_response is set. Each rule needs path_patterns and/or host_headers."
  default     = {}

  validation {
    condition     = alltrue([for r in values(var.listener_rules) : r.priority >= 1 && r.priority <= 50000 && (length(r.path_patterns) > 0 || length(r.host_headers) > 0)])
    error_message = "Each listener rule needs a priority between 1 and 50000 and at least one path_patterns or host_headers entry."
  }
}

# ---------------------------------------------------------------------------
# Access logs
# ---------------------------------------------------------------------------
variable "enable_access_logs" {
  type        = bool
  description = "Write ALB access logs to a new S3 bucket (SSE-S3, public access blocked, TLS-only)."
  default     = false
}

variable "access_logs_retention_days" {
  type        = number
  description = "Days before access log objects expire."
  default     = 30

  validation {
    condition     = var.access_logs_retention_days >= 1
    error_message = "access_logs_retention_days must be >= 1."
  }
}

variable "access_logs_force_destroy" {
  type        = bool
  description = "Let terraform destroy delete the log bucket even when it still holds logs. Set false in production."
  default     = true
}
