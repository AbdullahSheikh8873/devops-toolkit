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
  description = "AWS region to deploy the EKS cluster into."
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
# Network (from foundation/vpc)
# ---------------------------------------------------------------------------
variable "subnet_ids" {
  type        = list(string)
  description = "Private subnets in at least two AZs for the control plane ENIs and the nodes. From foundation/vpc: terraform output -json private_subnet_ids"

  validation {
    condition     = length(var.subnet_ids) >= 2 && alltrue([for id in var.subnet_ids : can(regex("^subnet-[0-9a-f]+$", id))])
    error_message = "subnet_ids must contain at least two subnet IDs (subnet-...) in different AZs."
  }
}

variable "additional_security_group_ids" {
  type        = list(string)
  description = "Extra security groups for the control plane ENIs. EKS always creates and uses its own cluster security group."
  default     = []

  validation {
    condition     = alltrue([for id in var.additional_security_group_ids : can(regex("^sg-[0-9a-f]+$", id))])
    error_message = "additional_security_group_ids must contain security group IDs (sg-...)."
  }
}

variable "endpoint_public_access" {
  type        = bool
  description = "Expose the Kubernetes API endpoint publicly (restricted to endpoint_public_access_cidrs). False = reachable only from inside the VPC."
  default     = true
}

variable "endpoint_public_access_cidrs" {
  type        = list(string)
  description = "CIDRs allowed to reach the public API endpoint, e.g. your IP as [\"203.0.113.10/32\"]. Required; 0.0.0.0/0 is rejected."

  validation {
    condition     = length(var.endpoint_public_access_cidrs) > 0 && alltrue([for c in var.endpoint_public_access_cidrs : can(cidrhost(c, 0)) && c != "0.0.0.0/0"])
    error_message = "endpoint_public_access_cidrs must contain valid IPv4 CIDRs and must not contain 0.0.0.0/0."
  }
}

# ---------------------------------------------------------------------------
# Cluster
# ---------------------------------------------------------------------------
variable "kubernetes_version" {
  type        = string
  description = "Kubernetes version. Use the newest one in standard support: aws eks describe-cluster-versions --query 'clusterVersions[].clusterVersion'. Upgrade one minor version at a time."
  default     = "1.35"

  validation {
    condition     = can(regex("^1\\.[0-9]{2}$", var.kubernetes_version))
    error_message = "kubernetes_version must look like 1.35."
  }
}

variable "support_type" {
  type        = string
  description = "STANDARD: the cluster is upgraded automatically when standard support ends. EXTENDED: stays on the old version but the control plane costs 6x more ($0.60/hour)."
  default     = "STANDARD"

  validation {
    condition     = contains(["STANDARD", "EXTENDED"], var.support_type)
    error_message = "support_type must be STANDARD or EXTENDED."
  }
}

variable "cluster_log_types" {
  type        = list(string)
  description = "Control plane log types sent to CloudWatch Logs. All five: api, audit, authenticator, controllerManager, scheduler (api and audit are the noisiest and costliest)."
  default     = ["audit", "authenticator"]

  validation {
    condition     = alltrue([for t in var.cluster_log_types : contains(["api", "audit", "authenticator", "controllerManager", "scheduler"], t)])
    error_message = "cluster_log_types may contain api, audit, authenticator, controllerManager and scheduler."
  }
}

variable "log_retention_days" {
  type        = number
  description = "CloudWatch Logs retention for control plane logs, in days."
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a value CloudWatch Logs accepts (1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, ...)."
  }
}

variable "kms_key_arn" {
  type        = string
  description = "Existing KMS key ARN for Kubernetes secrets encryption. Null = create a dedicated key with rotation. The cluster role is granted use of it."
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "kms_deletion_window_in_days" {
  type        = number
  description = "Waiting period before the created KMS key is deleted after destroy."
  default     = 7

  validation {
    condition     = var.kms_deletion_window_in_days >= 7 && var.kms_deletion_window_in_days <= 30
    error_message = "kms_deletion_window_in_days must be between 7 and 30."
  }
}

variable "deletion_protection" {
  type        = bool
  description = "Block cluster deletion. Off for easy cleanup; turn on for production."
  default     = false
}

variable "enable_irsa" {
  type        = bool
  description = "Create the IAM OIDC provider for IAM Roles for Service Accounts (IRSA), for tools that do not support EKS Pod Identity yet. Free."
  default     = true
}

# ---------------------------------------------------------------------------
# Access (access entries, not the aws-auth ConfigMap)
# ---------------------------------------------------------------------------
variable "bootstrap_cluster_creator_admin_permissions" {
  type        = bool
  description = "Give the identity that runs terraform apply cluster-admin access. Changing it later replaces the cluster."
  default     = true
}

variable "access_entries" {
  type = map(object({
    principal_arn = string
    policy        = optional(string, "AmazonEKSClusterAdminPolicy")
    namespaces    = optional(list(string), [])
  }))
  description = "Extra IAM principals (roles/users) with cluster access. policy is an EKS access policy name (AmazonEKSClusterAdminPolicy, AmazonEKSAdminPolicy, AmazonEKSEditPolicy, AmazonEKSViewPolicy); namespaces empty = cluster-wide."
  default     = {}

  validation {
    condition     = alltrue([for e in values(var.access_entries) : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:(role|user)/", e.principal_arn))])
    error_message = "Every access_entries principal_arn must be an IAM role or user ARN."
  }

  validation {
    condition     = alltrue([for e in values(var.access_entries) : contains(["AmazonEKSClusterAdminPolicy", "AmazonEKSAdminPolicy", "AmazonEKSEditPolicy", "AmazonEKSViewPolicy"], e.policy)])
    error_message = "policy must be AmazonEKSClusterAdminPolicy, AmazonEKSAdminPolicy, AmazonEKSEditPolicy or AmazonEKSViewPolicy."
  }
}

# ---------------------------------------------------------------------------
# Managed node group
# ---------------------------------------------------------------------------
variable "node_instance_types" {
  type        = list(string)
  description = "Instance types of the managed node group (several types help Spot availability). t3.medium is the smallest practical size (17 pods per node)."
  default     = ["t3.medium"]

  validation {
    condition     = length(var.node_instance_types) > 0
    error_message = "node_instance_types must contain at least one instance type."
  }
}

variable "node_capacity_type" {
  type        = string
  description = "ON_DEMAND or SPOT (up to ~70% cheaper, nodes can be reclaimed)."
  default     = "ON_DEMAND"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.node_capacity_type)
    error_message = "node_capacity_type must be ON_DEMAND or SPOT."
  }
}

variable "node_ami_type" {
  type        = string
  description = "EKS-optimized AMI type. Use AL2023_ARM_64_STANDARD or BOTTLEROCKET_ARM_64 with Graviton instance types (t4g, m7g)."
  default     = "AL2023_x86_64_STANDARD"

  validation {
    condition     = contains(["AL2023_x86_64_STANDARD", "AL2023_ARM_64_STANDARD", "BOTTLEROCKET_x86_64", "BOTTLEROCKET_ARM_64"], var.node_ami_type)
    error_message = "node_ami_type must be AL2023_x86_64_STANDARD, AL2023_ARM_64_STANDARD, BOTTLEROCKET_x86_64 or BOTTLEROCKET_ARM_64."
  }
}

variable "node_min_size" {
  type        = number
  description = "Minimum number of nodes."
  default     = 1

  validation {
    condition     = var.node_min_size >= 0
    error_message = "node_min_size must be >= 0."
  }
}

variable "node_desired_size" {
  type        = number
  description = "Initial number of nodes. Only used at creation: later changes from a cluster autoscaler or Karpenter are kept."
  default     = 1

  validation {
    condition     = var.node_desired_size >= var.node_min_size && var.node_desired_size <= var.node_max_size
    error_message = "node_desired_size must be between node_min_size and node_max_size."
  }
}

variable "node_max_size" {
  type        = number
  description = "Maximum number of nodes."
  default     = 3

  validation {
    condition     = var.node_max_size >= 1 && var.node_max_size >= var.node_min_size
    error_message = "node_max_size must be >= 1 and >= node_min_size."
  }
}

variable "node_disk_size" {
  type        = number
  description = "Root volume size of each node in GiB (gp3, encrypted)."
  default     = 20

  validation {
    condition     = var.node_disk_size >= 20 && var.node_disk_size <= 16384
    error_message = "node_disk_size must be between 20 and 16384 GiB."
  }
}

variable "node_labels" {
  type        = map(string)
  description = "Kubernetes labels for the nodes."
  default     = {}
}

variable "node_metadata_hop_limit" {
  type        = number
  description = "IMDSv2 hop limit on the nodes. 2 lets pods reach IMDS (the EKS default); 1 blocks it, which is safer once every workload uses Pod Identity / IRSA."
  default     = 2

  validation {
    condition     = contains([1, 2], var.node_metadata_hop_limit)
    error_message = "node_metadata_hop_limit must be 1 or 2."
  }
}

# ---------------------------------------------------------------------------
# Add-ons
# ---------------------------------------------------------------------------
variable "addon_versions" {
  type        = map(string)
  description = "Pin add-on versions, e.g. { coredns = \"v1.12.4-eksbuild.1\" }. Add-ons not listed get the EKS default for the Kubernetes version."
  default     = {}

  validation {
    condition     = alltrue([for k in keys(var.addon_versions) : contains(["vpc-cni", "kube-proxy", "eks-pod-identity-agent", "coredns", "aws-ebs-csi-driver"], k)])
    error_message = "addon_versions keys must be vpc-cni, kube-proxy, eks-pod-identity-agent, coredns or aws-ebs-csi-driver."
  }
}
