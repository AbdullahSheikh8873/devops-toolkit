# AWS — IAM foundation (`foundation/iam`)

Account-level identity baseline: password policy, role-based groups with MFA enforcement, optional users, a reusable EC2 instance role, a GitHub Actions OIDC role and an example least-privilege policy.

## What this creates

- **Account password policy** (14+ chars, all character classes, 90-day rotation, 24 remembered). One per account; turn off with `manage_password_policy = false` if another stack owns it.
- **IAM groups** `<project>-<env>-admins | developers | read-only` with AWS managed policies (`AdministratorAccess`, `PowerUserAccess` + `IAMReadOnlyAccess`, `ReadOnlyAccess`). Fully configurable via `groups`.
- **MFA enforcement policy** attached to every group: until a user signs in with MFA they can only set up MFA and change their own password.
- **Optional IAM users** (`users`, empty by default) with group membership and a console login profile (random 24-char password, reset required at first sign-in).
- **EC2 instance role + instance profile** `<project>-<env>-ec2-instance-role` with `AmazonSSMManagedInstanceCore` (Session Manager instead of SSH) and optionally `CloudWatchAgentServerPolicy`.
- **GitHub Actions OIDC** (`enable_github_oidc = true`): the `token.actions.githubusercontent.com` provider and role `<project>-<env>-github-actions`, trusted only for `repo:<org>/<repo>` on the listed branches / environments.
- **Example customer-managed policy** `<project>-<env>-example-app-read` built with `aws_iam_policy_document`: list/read one S3 prefix, read SSM parameters under `/<project>/<env>/`, decrypt only via SSM.

## Architecture

```mermaid
flowchart LR
  subgraph people[People]
    u[IAM users<br/>optional] --> g1[admins]
    u --> g2[developers]
    u --> g3[read-only]
  end
  mfa[enforce-mfa policy] -.-> g1 & g2 & g3
  gh[GitHub Actions<br/>org/repo@main] -->|OIDC token| oidc[OIDC provider] --> ghr[github-actions role]
  ec2[EC2 instances] -->|instance profile| er[ec2-instance-role<br/>SSM + CW agent]
  ex[example-app-read policy] -.optional.-> er
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with IAM admin rights (`iam:*` on users, groups, roles, policies, OIDC providers, account password policy).
- No other folder is required. Optional: remote state from `terraform/aws/00-backend`.
- For GitHub OIDC: the GitHub org and repository names.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `attach_example_policy_to_ec2_role` | Attach the example policy to the EC2 instance role. | `bool` | `false` | no |
| `create_ec2_instance_role` | Create a reusable EC2 instance role + instance profile with SSM Session Manager access. | `bool` | `true` | no |
| `create_example_app_policy` | Create the example customer-managed least-privilege policy (read one S3 prefix + one SSM parameter path). | `bool` | `true` | no |
| `create_github_oidc_provider` | Create the token.actions.githubusercontent.com OIDC provider. Set false if the account already has one (only one per account) and pass github_oidc_provider_arn. | `bool` | `true` | no |
| `ec2_role_additional_policy_arns` | Extra IAM policy ARNs to attach to the EC2 instance role. | `list(string)` | `[]` | no |
| `ec2_role_attach_cloudwatch_agent` | Also attach CloudWatchAgentServerPolicy to the EC2 role so the CloudWatch agent can ship metrics and logs. | `bool` | `true` | no |
| `enable_github_oidc` | Create a GitHub Actions OIDC trust (provider + role) so workflows can assume an AWS role without long-lived keys. | `bool` | `false` | no |
| `enforce_mfa` | Attach a policy to every group that denies everything except self-service MFA setup until the user signs in with MFA. | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `example_app_bucket_name` | S3 bucket the example policy grants read access to. Defaults to "&lt;project&gt;-&lt;env&gt;-app-data". | `string` | `null` | no |
| `example_app_bucket_prefix` | Object key prefix inside example_app_bucket_name the example policy is limited to. | `string` | `"app/"` | no |
| `github_allow_pull_requests` | Also allow workflows triggered by pull_request events. Keep false unless the role is read-only. | `bool` | `false` | no |
| `github_branches` | Branches whose workflows may assume the role (matched against the token's `sub` claim). | `list(string)` | `["main"]` | no |
| `github_environments` | GitHub deployment environments whose jobs may also assume the role (jobs with `environment:` get an environment-based `sub` claim). | `list(string)` | `[]` | no |
| `github_oidc_provider_arn` | ARN of an existing GitHub OIDC provider, used when create_github_oidc_provider = false. | `string` | `null` | no |
| `github_org` | GitHub organization or user that owns the repository allowed to assume the role. | `string` | `""` | no |
| `github_repo` | Repository name (without the org) allowed to assume the role. | `string` | `""` | no |
| `github_role_max_session_duration` | Maximum session duration of the GitHub Actions role, in seconds. | `number` | `3600` | no |
| `github_role_policy_arns` | IAM policy ARNs attached to the GitHub Actions role. Empty by default: grant only what the pipeline needs. | `list(string)` | `[]` | no |
| `groups` | IAM groups to create, keyed by short name (group name becomes "&lt;project&gt;-&lt;env&gt;-&lt;key&gt;"). Values are AWS managed policy names attached to the group. | `map(object({ managed_policy_names = list(string) path = optional(string, "/") }))` | `{ admins = { managed_policy_names = ["AdministratorAccess"] } developers = { managed_policy_names = ["PowerUserAccess", "IAMReadOnlyAccess"] } read-only = { managed_policy_names = ["ReadOnlyAccess"] } }` | no |
| `manage_password_policy` | Manage the account-wide IAM password policy. There is only one per account: set false if another stack owns it. | `bool` | `true` | no |
| `password_policy` | Account password policy settings. Upper/lowercase, numbers and symbols are always required. | `object({ minimum_password_length = optional(number, 14) max_password_age = optional(number, 90) password_reuse_prevention = optional(number, 24) hard_expiry = optional(bool, false) })` | `{}` | no |
| `pgp_key` | Optional PGP public key (base64) or "keybase:&lt;username&gt;" to encrypt initial console passwords. Leave null to get them as a sensitive output. | `string` | `null` | no |
| `region` | AWS region for the provider. IAM is global; the region only affects API endpoints and region-scoped ARNs in the example policy. | `string` | `"us-east-1"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `users` | Optional IAM users keyed by user name. `groups` are keys of var.groups. Prefer IAM Identity Center (SSO) for people; use this for small accounts and labs. | `map(object({ groups = list(string) console_access = optional(bool, true) path = optional(string, "/") }))` | `{}` | no |
| `users_force_destroy` | Let `terraform destroy` delete users that still have access keys, MFA devices or login profiles created outside Terraform. | `bool` | `false` | no |

## Outputs

| Name | Description |
|------|-------------|
| `console_sign_in_url` | IAM user sign-in URL for this account. |
| `ec2_instance_profile_arn` | Instance profile ARN to pass to EC2 / launch templates. |
| `ec2_instance_profile_name` | Instance profile name to pass to EC2 / launch templates (iam_instance_profile). |
| `ec2_instance_role_arn` | ARN of the reusable EC2 instance role. |
| `ec2_instance_role_name` | Name of the reusable EC2 instance role (null when create_ec2_instance_role = false). |
| `enforce_mfa_policy_arn` | ARN of the MFA-enforcing policy attached to every group (null when enforce_mfa = false). |
| `example_app_policy_arn` | ARN of the example least-privilege policy (null when create_example_app_policy = false). |
| `example_app_policy_json` | JSON of the example least-privilege policy, for review. |
| `github_actions_role_arn` | Role ARN for aws-actions/configure-aws-credentials `role-to-assume` (null when enable_github_oidc = false). |
| `github_oidc_provider_arn` | ARN of the GitHub Actions OIDC provider (created or existing; null when enable_github_oidc = false). |
| `group_arns` | IAM group ARNs, keyed by the var.groups key. |
| `group_names` | IAM group names, keyed by the var.groups key. |
| `user_arns` | ARNs of the IAM users created from var.users. |
| `user_encrypted_passwords` | PGP-encrypted initial console passwords (only when pgp_key is set). Decrypt with: echo &lt;value&gt; \| base64 -d \| gpg -d |
| `user_initial_passwords` | Initial console passwords (only when pgp_key is null). Users must change them at first sign-in. Read with: terraform output -json user_initial_passwords |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/foundation/iam
cp terraform.tfvars.example terraform.tfvars   # set project, owner, users, GitHub settings
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Initial console passwords (when `pgp_key` is not set):

```bash
terraform output -json user_initial_passwords
terraform output console_sign_in_url
```

Use the EC2 instance profile from other folders (e.g. `compute/ec2`, `compute/asg`):

```bash
terraform output -raw ec2_instance_profile_name
```

Use the GitHub role in a workflow:

```yaml
permissions:
  id-token: write   # required for OIDC
  contents: read
steps:
  - uses: aws-actions/configure-aws-credentials@v4
    with:
      role-to-assume: <github_actions_role_arn output>
      aws-region: us-east-1
```

## Estimated monthly cost

| Item | Approx. USD / month |
|---|---|
| IAM users, groups, roles, policies, OIDC provider, password policy | **$0** (IAM is free) |

Prices are estimates. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Users who created access keys, MFA devices or SSH keys outside Terraform block deletion. Remove them in the console first, or set `users_force_destroy = true` and apply before destroying.
- Destroying the password policy resets the account to the AWS default policy.
- Instance profiles still attached to running EC2 instances block deletion: destroy the compute folders first.

## Security notes

- **Prefer IAM Identity Center (SSO)** for human access in real organizations; IAM users here are for small accounts and labs.
- MFA enforcement also applies to **CLI access keys**: users must call `aws sts get-session-token --serial-number <mfa-arn> --token-code <code>` to get MFA-backed credentials. Roles (EC2, GitHub OIDC) are not affected.
- `admins` gets `AdministratorAccess`; keep membership minimal and protect the root user with hardware MFA.
- The GitHub role trusts only exact `sub` claims (branches/environments of one repo). Never use `repo:<org>/*` and keep `github_allow_pull_requests = false` for roles that can write.
- `github_role_policy_arns` is empty by default: attach least-privilege policies only.
- Initial passwords live in Terraform state when `pgp_key` is null: protect the state bucket (SSE-KMS, restricted access), and users must change the password at first sign-in.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `EntityAlreadyExists: Provider with url https://token.actions.githubusercontent.com already exists` | The account already has a GitHub OIDC provider | `create_github_oidc_provider = false` and pass `github_oidc_provider_arn` |
| `DeleteConflict: Cannot delete entity, must delete login profile / access keys / MFA device first` | User has credentials created outside Terraform | Remove them in the console or set `users_force_destroy = true` |
| `Not authorized to perform sts:AssumeRoleWithWebIdentity` in GitHub Actions | Branch/environment not in the `sub` list, or `id-token: write` missing | Check `github_branches` / `github_environments` and workflow permissions |
| Users get `AccessDenied` on everything after sign-in | MFA not set up yet (MFA policy) | Assign an MFA device under *Security credentials*, sign out and back in |
| `Invalid value for variable` on `users` | A user references a group key that does not exist | Use keys from `groups` (`admins`, `developers`, `read-only` by default) |
