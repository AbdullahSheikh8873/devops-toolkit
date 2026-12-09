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
  description = "AWS region to create the volume in."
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
# Placement and attachment
# ---------------------------------------------------------------------------
variable "name" {
  type        = string
  description = "Volume role, used in its Name tag: <project>-<env>-<name>."
  default     = "data"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,30}$", var.name))
    error_message = "name must be 1-31 chars: lowercase letters, digits and hyphens."
  }
}

variable "instance_id" {
  type        = string
  description = "EC2 instance to attach the volume to. Null = standalone volume. The volume is created in the instance's AZ. From compute/ec2: terraform output -raw instance_id"
  default     = null

  validation {
    condition     = var.instance_id == null || can(regex("^i-[0-9a-f]{8,17}$", var.instance_id))
    error_message = "instance_id must be an EC2 instance ID (i-...)."
  }
}

variable "availability_zone" {
  type        = string
  description = "AZ of the volume, e.g. us-east-1a. Required when instance_id is null; ignored otherwise (the instance's AZ wins)."
  default     = null

  validation {
    condition     = var.availability_zone != null || var.instance_id != null
    error_message = "Set availability_zone, or instance_id so the volume is created in the instance's AZ."
  }

  validation {
    condition     = var.availability_zone == null || can(regex("^[a-z]{2}(-gov)?-[a-z]+-[0-9][a-z]$", var.availability_zone))
    error_message = "availability_zone must look like an AZ name, e.g. us-east-1a."
  }
}

variable "device_name" {
  type        = string
  description = "Device name exposed to the instance. On Nitro instances it shows up as /dev/nvme<N>n1 whatever the name."
  default     = "/dev/sdf"

  validation {
    condition     = can(regex("^/dev/(sd[f-p]|xvd[f-p])$", var.device_name))
    error_message = "device_name must be /dev/sdf ... /dev/sdp (or /dev/xvdf ... /dev/xvdp)."
  }
}

variable "stop_instance_before_detaching" {
  type        = bool
  description = "Stop the instance before detaching the volume on destroy/replace, so a mounted filesystem is not cut off mid-write."
  default     = false
}

# ---------------------------------------------------------------------------
# Volume (gp3)
# ---------------------------------------------------------------------------
variable "size" {
  type        = number
  description = "Volume size in GiB."
  default     = 10

  validation {
    condition     = var.size >= 1 && var.size <= 65536
    error_message = "size must be between 1 and 65536 GiB (gp3 limit)."
  }
}

variable "iops" {
  type        = number
  description = "Provisioned IOPS. 3000 is the free gp3 baseline; above it, at most 500 IOPS per GiB."
  default     = 3000

  validation {
    condition     = var.iops >= 3000 && var.iops <= 80000 && (var.iops == 3000 || var.iops <= var.size * 500)
    error_message = "iops must be between 3000 and 80000, and at most 500 x size above the 3000 baseline."
  }
}

variable "throughput" {
  type        = number
  description = "Provisioned throughput in MiB/s. 125 is the free gp3 baseline; at most 0.25 MiB/s per provisioned IOPS."
  default     = 125

  validation {
    condition     = var.throughput >= 125 && var.throughput <= 2000 && (var.throughput == 125 || var.throughput <= var.iops / 4)
    error_message = "throughput must be between 125 and 2000 MiB/s, and at most iops / 4 above the 125 baseline."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Customer-managed KMS key for volume encryption. Null = the AWS-managed aws/ebs key. From security/kms: terraform output -raw key_arn"
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN (arn:aws:kms:...)."
  }
}

variable "final_snapshot" {
  type        = bool
  description = "Take a snapshot when the volume is destroyed. Off for easy cleanup; turn on for production."
  default     = false
}

# ---------------------------------------------------------------------------
# Snapshots (Data Lifecycle Manager)
# ---------------------------------------------------------------------------
variable "enable_snapshots" {
  type        = bool
  description = "Create a Data Lifecycle Manager policy that snapshots this volume on a schedule."
  default     = true
}

variable "snapshot_interval_hours" {
  type        = number
  description = "Hours between snapshots."
  default     = 24

  validation {
    condition     = contains([1, 2, 3, 4, 6, 8, 12, 24], var.snapshot_interval_hours)
    error_message = "snapshot_interval_hours must be one of 1, 2, 3, 4, 6, 8, 12, 24."
  }
}

variable "snapshot_time" {
  type        = string
  description = "UTC start time (HH:MM) of the first snapshot each day."
  default     = "03:00"

  validation {
    condition     = can(regex("^([01][0-9]|2[0-3]):[0-5][0-9]$", var.snapshot_time))
    error_message = "snapshot_time must be HH:MM in 24-hour UTC time."
  }
}

variable "snapshot_retain_count" {
  type        = number
  description = "Number of snapshots to keep; older ones are deleted."
  default     = 7

  validation {
    condition     = var.snapshot_retain_count >= 1 && var.snapshot_retain_count <= 1000
    error_message = "snapshot_retain_count must be between 1 and 1000."
  }
}
