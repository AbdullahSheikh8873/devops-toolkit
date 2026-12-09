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
  description = "AWS region to deploy the VPC into."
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
# Addressing
# ---------------------------------------------------------------------------
variable "vpc_cidr" {
  type        = string
  description = "IPv4 CIDR block of the VPC. /16 to /20 recommended so the default /24 (or smaller) subnets fit."
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && tonumber(split("/", var.vpc_cidr)[1]) >= 16 && tonumber(split("/", var.vpc_cidr)[1]) <= 24
    error_message = "vpc_cidr must be a valid IPv4 CIDR between /16 and /24."
  }
}

variable "az_count" {
  type        = number
  description = "Number of Availability Zones to spread subnets across (one public, private and database subnet per AZ)."
  default     = 2

  validation {
    condition     = var.az_count >= 1 && var.az_count <= 6
    error_message = "az_count must be between 1 and 6."
  }
}

variable "subnet_newbits" {
  type        = number
  description = "Bits added to the VPC prefix for each computed subnet (8 on a /16 gives /24 subnets). Ignored for tiers with explicit CIDR lists."
  default     = 8

  validation {
    condition     = var.subnet_newbits >= 2 && var.subnet_newbits <= 12
    error_message = "subnet_newbits must be between 2 and 12."
  }

  validation {
    # Computed layout uses netnums 0-5 (public), 10-15 (private), 20-25 (database): needs >= 5 bits, and subnets no smaller than /28.
    condition = (
      (length(var.public_subnet_cidrs) > 0 && length(var.private_subnet_cidrs) > 0 && length(var.database_subnet_cidrs) > 0) ||
      (var.subnet_newbits >= 5 && tonumber(split("/", var.vpc_cidr)[1]) + var.subnet_newbits <= 28)
    )
    error_message = "With computed subnets, subnet_newbits must be >= 5 and vpc prefix + subnet_newbits must be <= 28."
  }
}

variable "public_subnet_cidrs" {
  type        = list(string)
  description = "Explicit public subnet CIDRs, one per AZ. Empty = computed: cidrsubnet(vpc_cidr, subnet_newbits, 0..az_count-1)."
  default     = []

  validation {
    condition     = alltrue([for c in var.public_subnet_cidrs : can(cidrhost(c, 0))])
    error_message = "Every public subnet CIDR must be a valid IPv4 CIDR."
  }

  validation {
    condition     = length(var.public_subnet_cidrs) == 0 || length(var.public_subnet_cidrs) == var.az_count
    error_message = "public_subnet_cidrs must be empty or contain exactly az_count entries."
  }
}

variable "private_subnet_cidrs" {
  type        = list(string)
  description = "Explicit private (application) subnet CIDRs, one per AZ. Empty = computed from netnum 10 upwards."
  default     = []

  validation {
    condition     = alltrue([for c in var.private_subnet_cidrs : can(cidrhost(c, 0))])
    error_message = "Every private subnet CIDR must be a valid IPv4 CIDR."
  }

  validation {
    condition     = length(var.private_subnet_cidrs) == 0 || length(var.private_subnet_cidrs) == var.az_count
    error_message = "private_subnet_cidrs must be empty or contain exactly az_count entries."
  }
}

variable "database_subnet_cidrs" {
  type        = list(string)
  description = "Explicit database subnet CIDRs, one per AZ. Empty = computed from netnum 20 upwards."
  default     = []

  validation {
    condition     = alltrue([for c in var.database_subnet_cidrs : can(cidrhost(c, 0))])
    error_message = "Every database subnet CIDR must be a valid IPv4 CIDR."
  }

  validation {
    condition     = length(var.database_subnet_cidrs) == 0 || length(var.database_subnet_cidrs) == var.az_count
    error_message = "database_subnet_cidrs must be empty or contain exactly az_count entries."
  }
}

variable "map_public_ip_on_launch" {
  type        = bool
  description = "Auto-assign public IPv4 addresses in public subnets. Off by default: AWS charges for every public IPv4, assign them explicitly where needed."
  default     = false
}

variable "create_database_subnet_group" {
  type        = bool
  description = "Create an RDS DB subnet group from the database subnets (free; used by the database folders)."
  default     = true
}

# ---------------------------------------------------------------------------
# NAT Gateway (expensive: off by default)
# ---------------------------------------------------------------------------
variable "enable_nat_gateway" {
  type        = bool
  description = "Create NAT Gateway(s) so private subnets can reach the internet. ~$33/month each plus data processing."
  default     = false
}

variable "single_nat_gateway" {
  type        = bool
  description = "Use one shared NAT Gateway (cheaper, single-AZ failure domain) instead of one per AZ (highly available)."
  default     = true
}

# ---------------------------------------------------------------------------
# VPC Flow Logs
# ---------------------------------------------------------------------------
variable "enable_flow_logs" {
  type        = bool
  description = "Send VPC Flow Logs to CloudWatch Logs."
  default     = true
}

variable "flow_logs_traffic_type" {
  type        = string
  description = "Traffic captured by flow logs: REJECT (cheapest, security-focused), ACCEPT or ALL."
  default     = "REJECT"

  validation {
    condition     = contains(["ACCEPT", "REJECT", "ALL"], var.flow_logs_traffic_type)
    error_message = "flow_logs_traffic_type must be ACCEPT, REJECT or ALL."
  }
}

variable "flow_logs_retention_days" {
  type        = number
  description = "CloudWatch Logs retention for flow logs, in days."
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.flow_logs_retention_days)
    error_message = "flow_logs_retention_days must be a value CloudWatch Logs accepts (1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, ...)."
  }
}

variable "flow_logs_kms_key_arn" {
  type        = string
  description = "Optional KMS key ARN to encrypt the flow log group (CloudWatch Logs encrypts with an AWS-owned key otherwise). The key policy must allow the logs service."
  default     = null

  validation {
    condition     = var.flow_logs_kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.flow_logs_kms_key_arn))
    error_message = "flow_logs_kms_key_arn must be a KMS key ARN."
  }
}

# ---------------------------------------------------------------------------
# VPC endpoints
# ---------------------------------------------------------------------------
variable "enable_s3_gateway_endpoint" {
  type        = bool
  description = "Create the S3 gateway endpoint (free) on all route tables: S3 traffic stays on the AWS network and skips the NAT Gateway."
  default     = true
}

variable "interface_endpoints" {
  type        = list(string)
  description = "Interface endpoint service short names in the private subnets, e.g. [\"ssm\", \"ssmmessages\", \"ec2messages\", \"ecr.api\", \"ecr.dkr\", \"logs\"]. ~$7.30/month per endpoint per AZ."
  default     = []

  validation {
    condition     = alltrue([for s in var.interface_endpoints : can(regex("^[a-z0-9][a-z0-9.-]*$", s))])
    error_message = "Use service short names such as ssm or ecr.api (without com.amazonaws.<region>.)."
  }
}
