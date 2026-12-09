output "group_names" {
  description = "IAM group names, keyed by the var.groups key."
  value       = { for k, g in aws_iam_group.this : k => g.name }
}

output "group_arns" {
  description = "IAM group ARNs, keyed by the var.groups key."
  value       = { for k, g in aws_iam_group.this : k => g.arn }
}

output "enforce_mfa_policy_arn" {
  description = "ARN of the MFA-enforcing policy attached to every group (null when enforce_mfa = false)."
  value       = try(aws_iam_policy.enforce_mfa[0].arn, null)
}

output "user_arns" {
  description = "ARNs of the IAM users created from var.users."
  value       = { for k, u in aws_iam_user.this : k => u.arn }
}

output "user_initial_passwords" {
  description = "Initial console passwords (only when pgp_key is null). Users must change them at first sign-in. Read with: terraform output -json user_initial_passwords"
  value       = { for k, p in aws_iam_user_login_profile.this : k => p.password }
  sensitive   = true
}

output "user_encrypted_passwords" {
  description = "PGP-encrypted initial console passwords (only when pgp_key is set). Decrypt with: echo <value> | base64 -d | gpg -d"
  value       = { for k, p in aws_iam_user_login_profile.this : k => p.encrypted_password }
}

output "console_sign_in_url" {
  description = "IAM user sign-in URL for this account."
  value       = "https://${local.account_id}.signin.aws.amazon.com/console"
}

output "ec2_instance_role_name" {
  description = "Name of the reusable EC2 instance role (null when create_ec2_instance_role = false)."
  value       = try(aws_iam_role.ec2[0].name, null)
}

output "ec2_instance_role_arn" {
  description = "ARN of the reusable EC2 instance role."
  value       = try(aws_iam_role.ec2[0].arn, null)
}

output "ec2_instance_profile_name" {
  description = "Instance profile name to pass to EC2 / launch templates (iam_instance_profile)."
  value       = try(aws_iam_instance_profile.ec2[0].name, null)
}

output "ec2_instance_profile_arn" {
  description = "Instance profile ARN to pass to EC2 / launch templates."
  value       = try(aws_iam_instance_profile.ec2[0].arn, null)
}

output "github_oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC provider (created or existing; null when enable_github_oidc = false)."
  value       = local.github_oidc_provider_arn
}

output "github_actions_role_arn" {
  description = "Role ARN for aws-actions/configure-aws-credentials `role-to-assume` (null when enable_github_oidc = false)."
  value       = try(aws_iam_role.github_actions[0].arn, null)
}

output "example_app_policy_arn" {
  description = "ARN of the example least-privilege policy (null when create_example_app_policy = false)."
  value       = try(aws_iam_policy.example_app[0].arn, null)
}

output "example_app_policy_json" {
  description = "JSON of the example least-privilege policy, for review."
  value       = data.aws_iam_policy_document.example_app.json
}
