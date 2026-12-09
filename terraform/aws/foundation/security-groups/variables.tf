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
  description = "AWS region of the VPC."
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
# Inputs from other folders
# ---------------------------------------------------------------------------
variable "vpc_id" {
  type        = string
  description = "VPC to create the security groups in. From foundation/vpc: terraform output -raw vpc_id"

  validation {
    condition     = can(regex("^vpc-[0-9a-f]{8,17}$", var.vpc_id))
    error_message = "vpc_id must look like vpc-0123456789abcdef0."
  }
}

# ---------------------------------------------------------------------------
# Access rules
# ---------------------------------------------------------------------------
variable "ssh_allowed_cidrs" {
  type        = list(string)
  description = "CIDRs allowed to SSH to the bastion, e.g. your office/home IP as [\"203.0.113.10/32\"]. Required; 0.0.0.0/0 is rejected."

  validation {
    condition     = length(var.ssh_allowed_cidrs) > 0 && alltrue([for c in var.ssh_allowed_cidrs : can(cidrhost(c, 0))])
    error_message = "ssh_allowed_cidrs must contain at least one valid IPv4 CIDR."
  }

  validation {
    condition     = !contains(var.ssh_allowed_cidrs, "0.0.0.0/0")
    error_message = "Opening SSH to 0.0.0.0/0 is not allowed. Use your own IP (/32) or prefer SSM Session Manager."
  }
}

variable "alb_ingress_cidrs_ipv4" {
  type        = list(string)
  description = "IPv4 CIDRs allowed to reach the ALB on 80/443. Internet-facing by default."
  default     = ["0.0.0.0/0"]

  validation {
    condition     = alltrue([for c in var.alb_ingress_cidrs_ipv4 : can(cidrhost(c, 0))])
    error_message = "Every entry must be a valid IPv4 CIDR."
  }
}

variable "alb_ingress_cidrs_ipv6" {
  type        = list(string)
  description = "IPv6 CIDRs allowed to reach the ALB on 80/443 (only matters for dual-stack load balancers)."
  default     = ["::/0"]

  validation {
    condition     = alltrue([for c in var.alb_ingress_cidrs_ipv6 : can(cidrhost(c, 0))])
    error_message = "Every entry must be a valid IPv6 CIDR."
  }
}

variable "app_ports" {
  type        = list(number)
  description = "Ports the web/app tier listens on; only the ALB security group may reach them."
  default     = [80]

  validation {
    condition     = length(var.app_ports) > 0 && alltrue([for p in var.app_ports : p >= 1 && p <= 65535 && floor(p) == p])
    error_message = "app_ports must contain valid TCP ports (1-65535)."
  }
}

variable "allow_ssh_from_bastion" {
  type        = bool
  description = "Allow SSH (22) from the bastion security group to the app tier."
  default     = true
}

variable "database_engine" {
  type        = string
  description = "Database engine, used to pick the database port: postgres, mysql, mariadb, aurora-postgresql, aurora-mysql, sqlserver, oracle."
  default     = "postgres"

  validation {
    condition     = contains(["postgres", "mysql", "mariadb", "aurora-postgresql", "aurora-mysql", "sqlserver", "oracle"], var.database_engine)
    error_message = "database_engine must be one of: postgres, mysql, mariadb, aurora-postgresql, aurora-mysql, sqlserver, oracle."
  }
}

variable "database_port" {
  type        = number
  description = "Override the database port (leave null to use the engine default)."
  default     = null

  validation {
    condition     = var.database_port == null || (try(var.database_port >= 1 && var.database_port <= 65535, false))
    error_message = "database_port must be between 1 and 65535."
  }
}

variable "redis_port" {
  type        = number
  description = "Port of the Redis/Valkey cache."
  default     = 6379

  validation {
    condition     = var.redis_port >= 1 && var.redis_port <= 65535
    error_message = "redis_port must be between 1 and 65535."
  }
}

variable "app_egress_cidrs_ipv4" {
  type        = list(string)
  description = "Destinations the app and bastion tiers may reach on any port (package updates, APIs). Narrow this for production."
  default     = ["0.0.0.0/0"]

  validation {
    condition     = alltrue([for c in var.app_egress_cidrs_ipv4 : can(cidrhost(c, 0))])
    error_message = "Every entry must be a valid IPv4 CIDR."
  }
}
