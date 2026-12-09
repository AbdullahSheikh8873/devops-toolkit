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
  description = "AWS region to launch the instance in."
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
variable "subnet_id" {
  type        = string
  description = "Subnet to launch the instance in. Public subnet for a directly reachable demo, private subnet behind an ALB. From foundation/vpc: terraform output -json public_subnet_ids / private_subnet_ids"

  validation {
    condition     = can(regex("^subnet-[0-9a-f]+$", var.subnet_id))
    error_message = "subnet_id must be a subnet ID (subnet-...)."
  }
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security groups attached to the instance. From foundation/security-groups: terraform output -raw app_security_group_id"

  validation {
    condition     = length(var.security_group_ids) > 0 && alltrue([for id in var.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))])
    error_message = "security_group_ids must contain at least one security group ID (sg-...)."
  }
}

variable "associate_public_ip_address" {
  type        = bool
  description = "Give the instance a public IPv4 address (only works in a public subnet; AWS charges ~$3.65/month per public IPv4)."
  default     = false
}

variable "enable_elastic_ip" {
  type        = bool
  description = "Attach an Elastic IP (a stable public IPv4 that survives stop/start). Only for instances in a public subnet."
  default     = false
}

# ---------------------------------------------------------------------------
# Instance
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Role of the instance, used in its name: <project>-<env>-<name>."
  default     = "web"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "name must be 1-20 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type. The AMI architecture (x86_64 or arm64) follows it automatically, e.g. t4g.micro gets an arm64 AMI."
  default     = "t3.micro"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*\\.[a-z0-9]+$", var.instance_type))
    error_message = "instance_type must look like an EC2 instance type, e.g. t3.micro."
  }
}

variable "os" {
  type        = string
  description = "Operating system of the AMI looked up from the public SSM parameters: ubuntu-24.04 or al2023 (Amazon Linux 2023). Ignored when ami_id is set."
  default     = "ubuntu-24.04"

  validation {
    condition     = contains(["ubuntu-24.04", "al2023"], var.os)
    error_message = "os must be ubuntu-24.04 or al2023."
  }
}

variable "ami_id" {
  type        = string
  description = "Pin a specific AMI ID instead of the latest one for os. Set os to the matching family so the demo user data uses the right package manager."
  default     = null

  validation {
    condition     = var.ami_id == null || can(regex("^ami-[0-9a-f]+$", var.ami_id))
    error_message = "ami_id must be an AMI ID (ami-...)."
  }
}

variable "root_volume_size" {
  type        = number
  description = "Root volume size in GiB (gp3, encrypted)."
  default     = 10

  validation {
    condition     = var.root_volume_size >= 8 && var.root_volume_size <= 16384
    error_message = "root_volume_size must be between 8 and 16384 GiB."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Optional customer-managed KMS key ARN for the root volume. Null = the AWS-managed aws/ebs key."
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "public_key_path" {
  type        = string
  description = "Path to an SSH public key (e.g. ~/.ssh/id_ed25519.pub) to create a key pair from. Null = no key pair: use SSM Session Manager instead (recommended)."
  default     = null
}

variable "iam_instance_profile_name" {
  type        = string
  description = "Existing instance profile to attach, e.g. from foundation/iam (terraform output -raw ec2_instance_profile_name). Null = create a dedicated role + profile with SSM access."
  default     = null
}

variable "additional_policy_arns" {
  type        = list(string)
  description = "Extra managed policy ARNs attached to the role this folder creates (ignored when iam_instance_profile_name is set)."
  default     = []

  validation {
    condition     = alltrue([for arn in var.additional_policy_arns : can(regex("^arn:aws[a-z-]*:iam::", arn))])
    error_message = "additional_policy_arns must contain IAM policy ARNs."
  }
}

variable "enable_nginx_demo" {
  type        = bool
  description = "Install nginx with a demo page through user data. Needs outbound internet (public IP or NAT Gateway) for the package download."
  default     = true
}

variable "user_data" {
  type        = string
  description = "Your own user data script. Overrides enable_nginx_demo when set. Changing it replaces the instance."
  default     = null
}

variable "enable_detailed_monitoring" {
  type        = bool
  description = "1-minute CloudWatch metrics instead of 5-minute (~$2.10/month per instance)."
  default     = false
}

variable "cpu_credits" {
  type        = string
  description = "CPU credit mode for burstable (t*) instances. standard never bills extra; unlimited can add surplus-credit charges."
  default     = "standard"

  validation {
    condition     = contains(["standard", "unlimited"], var.cpu_credits)
    error_message = "cpu_credits must be standard or unlimited."
  }
}

variable "disable_api_termination" {
  type        = bool
  description = "Termination protection. Off for easy cleanup; turn on for production instances."
  default     = false
}
