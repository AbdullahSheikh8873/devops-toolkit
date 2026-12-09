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
  description = "AWS region for the provider. IAM is global; the region only affects API endpoints and region-scoped ARNs in the example policy."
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
# Account password policy
# ---------------------------------------------------------------------------
variable "manage_password_policy" {
  type        = bool
  description = "Manage the account-wide IAM password policy. There is only one per account: set false if another stack owns it."
  default     = true
}

variable "password_policy" {
  type = object({
    minimum_password_length   = optional(number, 14)
    max_password_age          = optional(number, 90)
    password_reuse_prevention = optional(number, 24)
    hard_expiry               = optional(bool, false)
  })
  description = "Account password policy settings. Upper/lowercase, numbers and symbols are always required."
  default     = {}

  validation {
    condition     = var.password_policy.minimum_password_length >= 14 && var.password_policy.minimum_password_length <= 128
    error_message = "minimum_password_length must be between 14 and 128 (CIS benchmark minimum is 14)."
  }

  validation {
    condition     = var.password_policy.max_password_age >= 0 && var.password_policy.max_password_age <= 1095
    error_message = "max_password_age must be between 0 (never expires) and 1095 days."
  }

  validation {
    condition     = var.password_policy.password_reuse_prevention >= 1 && var.password_policy.password_reuse_prevention <= 24
    error_message = "password_reuse_prevention must be between 1 and 24."
  }
}

# ---------------------------------------------------------------------------
# Groups and users
# ---------------------------------------------------------------------------
variable "groups" {
  type = map(object({
    managed_policy_names = list(string)
    path                 = optional(string, "/")
  }))
  description = "IAM groups to create, keyed by short name (group name becomes \"<project>-<env>-<key>\"). Values are AWS managed policy names attached to the group."
  default = {
    admins = {
      managed_policy_names = ["AdministratorAccess"]
    }
    developers = {
      managed_policy_names = ["PowerUserAccess", "IAMReadOnlyAccess"]
    }
    read-only = {
      managed_policy_names = ["ReadOnlyAccess"]
    }
  }

  validation {
    condition     = alltrue([for k in keys(var.groups) : can(regex("^[a-z0-9][a-z0-9-]{0,40}$", k))])
    error_message = "Group keys must be lowercase letters, digits and hyphens (max 41 chars)."
  }
}

variable "enforce_mfa" {
  type        = bool
  description = "Attach a policy to every group that denies everything except self-service MFA setup until the user signs in with MFA."
  default     = true
}

variable "users" {
  type = map(object({
    groups         = list(string)
    console_access = optional(bool, true)
    path           = optional(string, "/")
  }))
  description = "Optional IAM users keyed by user name. `groups` are keys of var.groups. Prefer IAM Identity Center (SSO) for people; use this for small accounts and labs."
  default     = {}

  validation {
    condition     = alltrue([for name in keys(var.users) : can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", name))])
    error_message = "User names may contain letters, digits and +=,.@_- (max 64 chars)."
  }

  validation {
    condition     = alltrue(flatten([for cfg in values(var.users) : [for group in cfg.groups : contains(keys(var.groups), group)]]))
    error_message = "Every group listed for a user must be a key of var.groups."
  }
}

variable "pgp_key" {
  type        = string
  description = "Optional PGP public key (base64) or \"keybase:<username>\" to encrypt initial console passwords. Leave null to get them as a sensitive output."
  default     = null
}

variable "users_force_destroy" {
  type        = bool
  description = "Let `terraform destroy` delete users that still have access keys, MFA devices or login profiles created outside Terraform."
  default     = false
}

# ---------------------------------------------------------------------------
# EC2 instance role
# ---------------------------------------------------------------------------
variable "create_ec2_instance_role" {
  type        = bool
  description = "Create a reusable EC2 instance role + instance profile with SSM Session Manager access."
  default     = true
}

variable "ec2_role_attach_cloudwatch_agent" {
  type        = bool
  description = "Also attach CloudWatchAgentServerPolicy to the EC2 role so the CloudWatch agent can ship metrics and logs."
  default     = true
}

variable "ec2_role_additional_policy_arns" {
  type        = list(string)
  description = "Extra IAM policy ARNs to attach to the EC2 instance role."
  default     = []

  validation {
    condition     = alltrue([for arn in var.ec2_role_additional_policy_arns : can(regex("^arn:aws[a-z-]*:iam::", arn))])
    error_message = "Every entry must be an IAM policy ARN."
  }
}

# ---------------------------------------------------------------------------
# GitHub Actions OIDC
# ---------------------------------------------------------------------------
variable "enable_github_oidc" {
  type        = bool
  description = "Create a GitHub Actions OIDC trust (provider + role) so workflows can assume an AWS role without long-lived keys."
  default     = false
}

variable "create_github_oidc_provider" {
  type        = bool
  description = "Create the token.actions.githubusercontent.com OIDC provider. Set false if the account already has one (only one per account) and pass github_oidc_provider_arn."
  default     = true
}

variable "github_oidc_provider_arn" {
  type        = string
  description = "ARN of an existing GitHub OIDC provider, used when create_github_oidc_provider = false."
  default     = null

  validation {
    condition     = var.github_oidc_provider_arn == null || can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:oidc-provider/token.actions.githubusercontent.com$", var.github_oidc_provider_arn))
    error_message = "github_oidc_provider_arn must be the ARN of the token.actions.githubusercontent.com OIDC provider."
  }

  validation {
    condition     = !var.enable_github_oidc || var.create_github_oidc_provider || var.github_oidc_provider_arn != null
    error_message = "Set github_oidc_provider_arn when create_github_oidc_provider = false."
  }
}

variable "github_org" {
  type        = string
  description = "GitHub organization or user that owns the repository allowed to assume the role."
  default     = ""

  validation {
    condition     = var.github_org == "" || can(regex("^[A-Za-z0-9][A-Za-z0-9-]{0,38}$", var.github_org))
    error_message = "github_org must be a valid GitHub organization or user name."
  }

  validation {
    condition     = !var.enable_github_oidc || var.github_org != ""
    error_message = "Set github_org when enable_github_oidc = true."
  }
}

variable "github_repo" {
  type        = string
  description = "Repository name (without the org) allowed to assume the role."
  default     = ""

  validation {
    condition     = var.github_repo == "" || can(regex("^[A-Za-z0-9._-]{1,100}$", var.github_repo))
    error_message = "github_repo must be a valid GitHub repository name."
  }

  validation {
    condition     = !var.enable_github_oidc || var.github_repo != ""
    error_message = "Set github_repo when enable_github_oidc = true."
  }
}

variable "github_branches" {
  type        = list(string)
  description = "Branches whose workflows may assume the role (matched against the token's `sub` claim)."
  default     = ["main"]

  validation {
    condition     = length(var.github_branches) > 0
    error_message = "Give at least one branch."
  }
}

variable "github_environments" {
  type        = list(string)
  description = "GitHub deployment environments whose jobs may also assume the role (jobs with `environment:` get an environment-based `sub` claim)."
  default     = []
}

variable "github_allow_pull_requests" {
  type        = bool
  description = "Also allow workflows triggered by pull_request events. Keep false unless the role is read-only."
  default     = false
}

variable "github_role_policy_arns" {
  type        = list(string)
  description = "IAM policy ARNs attached to the GitHub Actions role. Empty by default: grant only what the pipeline needs."
  default     = []

  validation {
    condition     = alltrue([for arn in var.github_role_policy_arns : can(regex("^arn:aws[a-z-]*:iam::", arn))])
    error_message = "Every entry must be an IAM policy ARN."
  }
}

variable "github_role_max_session_duration" {
  type        = number
  description = "Maximum session duration of the GitHub Actions role, in seconds."
  default     = 3600

  validation {
    condition     = var.github_role_max_session_duration >= 3600 && var.github_role_max_session_duration <= 43200
    error_message = "github_role_max_session_duration must be between 3600 and 43200 seconds."
  }
}

# ---------------------------------------------------------------------------
# Example least-privilege policy
# ---------------------------------------------------------------------------
variable "create_example_app_policy" {
  type        = bool
  description = "Create the example customer-managed least-privilege policy (read one S3 prefix + one SSM parameter path)."
  default     = true
}

variable "example_app_bucket_name" {
  type        = string
  description = "S3 bucket the example policy grants read access to. Defaults to \"<project>-<env>-app-data\"."
  default     = null
}

variable "example_app_bucket_prefix" {
  type        = string
  description = "Object key prefix inside example_app_bucket_name the example policy is limited to."
  default     = "app/"

  validation {
    condition     = can(regex("^[A-Za-z0-9!_.*'()/-]*$", var.example_app_bucket_prefix)) && !startswith(var.example_app_bucket_prefix, "/")
    error_message = "example_app_bucket_prefix must be a relative S3 key prefix such as \"app/\"."
  }
}

variable "attach_example_policy_to_ec2_role" {
  type        = bool
  description = "Attach the example policy to the EC2 instance role."
  default     = false
}
