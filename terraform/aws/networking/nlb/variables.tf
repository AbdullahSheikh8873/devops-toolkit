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
  description = "Subnets of the NLB, one per AZ: public subnets for internet-facing, private for internal. From foundation/vpc: terraform output -json public_subnet_ids"

  validation {
    condition     = length(var.subnet_ids) > 0 && alltrue([for id in var.subnet_ids : can(regex("^subnet-[0-9a-f]+$", id))])
    error_message = "subnet_ids must contain at least one subnet ID (subnet-...)."
  }
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups of the NLB. They can only be set when the NLB is created (empty = no security group: targets then see client traffic directly and must allow it). Recommended."
  default     = []

  validation {
    condition     = alltrue([for id in var.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))])
    error_message = "security_group_ids must contain security group IDs (sg-...)."
  }
}

variable "internal" {
  type        = bool
  description = "Internal NLB (private IPs only) instead of internet-facing."
  default     = false
}

# ---------------------------------------------------------------------------
# Load balancer
# ---------------------------------------------------------------------------
variable "enable_cross_zone_load_balancing" {
  type        = bool
  description = "Spread traffic evenly over targets in all AZs. Off by default: NLB cross-zone traffic is billed as inter-AZ data transfer ($0.01/GB each way)."
  default     = false
}

variable "enable_deletion_protection" {
  type        = bool
  description = "Block deletion of the NLB. Off for easy cleanup; turn on for production."
  default     = false
}

# ---------------------------------------------------------------------------
# Listener
# ---------------------------------------------------------------------------
variable "listener_port" {
  type        = number
  description = "Port the NLB listens on."
  default     = 80

  validation {
    condition     = var.listener_port >= 1 && var.listener_port <= 65535
    error_message = "listener_port must be between 1 and 65535."
  }
}

variable "listener_protocol" {
  type        = string
  description = "Listener protocol: TCP (pass-through), TLS (terminate TLS on the NLB, needs certificate_arn), UDP or TCP_UDP."
  default     = "TCP"

  validation {
    condition     = contains(["TCP", "TLS", "UDP", "TCP_UDP"], var.listener_protocol)
    error_message = "listener_protocol must be TCP, TLS, UDP or TCP_UDP."
  }
}

variable "certificate_arn" {
  type        = string
  description = "ACM certificate ARN, required when listener_protocol = TLS. From networking/acm: terraform output -raw certificate_arn"
  default     = null

  validation {
    condition     = var.certificate_arn == null || can(regex("^arn:aws[a-z-]*:acm:", var.certificate_arn))
    error_message = "certificate_arn must be an ACM certificate ARN."
  }

  validation {
    condition     = var.listener_protocol != "TLS" || var.certificate_arn != null
    error_message = "certificate_arn is required when listener_protocol = TLS."
  }
}

variable "ssl_policy" {
  type        = string
  description = "TLS security policy of a TLS listener (TLS 1.2 and 1.3, forward-secret ciphers only)."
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
  description = "instance (EC2 / Auto Scaling groups), ip (ECS tasks, on-premises IPs) or alb (an Application Load Balancer behind the NLB)."
  default     = "instance"

  validation {
    condition     = contains(["instance", "ip", "alb"], var.target_type)
    error_message = "target_type must be instance, ip or alb."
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
  description = "Protocol to the targets: TCP, TLS, UDP or TCP_UDP (alb targets need TCP)."
  default     = "TCP"

  validation {
    condition     = contains(["TCP", "TLS", "UDP", "TCP_UDP"], var.target_protocol)
    error_message = "target_protocol must be TCP, TLS, UDP or TCP_UDP."
  }
}

variable "health_check" {
  type = object({
    protocol            = optional(string, "TCP")
    port                = optional(string, "traffic-port")
    path                = optional(string)
    interval            = optional(number, 30)
    healthy_threshold   = optional(number, 3)
    unhealthy_threshold = optional(number, 3)
  })
  description = "Target health check. TCP checks the port is open; HTTP/HTTPS (set path) checks a URL."
  default     = {}

  validation {
    condition     = contains(["TCP", "HTTP", "HTTPS"], var.health_check.protocol)
    error_message = "health_check.protocol must be TCP, HTTP or HTTPS."
  }

  validation {
    condition     = var.health_check.protocol == "TCP" || var.health_check.path != null
    error_message = "health_check.path is required for HTTP/HTTPS health checks."
  }
}

variable "deregistration_delay" {
  type        = number
  description = "Seconds to drain connections from a target before removing it (AWS default is 300)."
  default     = 60

  validation {
    condition     = var.deregistration_delay >= 0 && var.deregistration_delay <= 3600
    error_message = "deregistration_delay must be between 0 and 3600 seconds."
  }
}

variable "preserve_client_ip" {
  type        = bool
  description = "Targets see the original client IP (their security group must then allow the client CIDRs). False = they see the NLB private IP."
  default     = true
}

variable "proxy_protocol_v2" {
  type        = bool
  description = "Send the client address in a Proxy Protocol v2 header (the target must understand it)."
  default     = false
}
