# AWS — SSM Parameter Store (`security/ssm-parameter-store`)

Application configuration in SSM Parameter Store under one hierarchy, `/<project>/<env>/<key>`: plain `String` and `StringList` parameters from a map, `SecureString` secrets encrypted with KMS from a sensitive map, and a read-only IAM policy for the whole hierarchy.

## What this creates

- **String / StringList parameters** from `parameters` (two examples by default: `app/log-level`, `app/feature-flags`). Standard tier (free), optional `allowed_pattern` and `data_type`.
- **SecureString parameters** from `secure_parameters` (empty by default), encrypted with `alias/aws/ssm` or `kms_key_arn`.
- **IAM policy** `<project>-<env>-ssm-read`: `GetParameter*` on the hierarchy only, plus `kms:Decrypt` through SSM.

## Architecture

```mermaid
flowchart LR
  tf[Terraform] --> plain[/acme/dev/app/log-level<br/>String, StringList/]
  tf --> secure[/acme/dev/app/api-key<br/>SecureString/]
  secure --> kms[KMS key<br/>aws/ssm or CMK]
  app[App role<br/>+ ssm-read policy] -->|GetParametersByPath| plain
  app -->|with-decryption| secure
  ecs[ECS task<br/>secrets valueFrom] -.-> secure
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with SSM and IAM (policy) permissions.
- No other folder is required. Optional: a key from `terraform/aws/security/kms` for `kms_key_arn`.
- Secret values come from outside the repo, e.g. `TF_VAR_secure_parameters` or a CI secret.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `create_read_policy` | Create an IAM managed policy that reads every parameter under path_prefix (and decrypts SecureStrings through SSM). | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `kms_key_arn` | Customer-managed KMS key ARN for SecureString parameters. Null = the AWS-managed alias/aws/ssm key. From security/kms: terraform output -raw key_arn | `string` | `null` | no |
| `parameters` | Non-secret parameters by key (the key becomes &lt;path_prefix&gt;/&lt;key&gt;, slashes allowed). type String uses value, type StringList uses values. Secrets go to secure_parameters. | `map(object({ type = optional(string, "String") value = optional(string) values = optional(list(string)) description = optional(string) tier = optional(string, "Standard") allowed_pattern = optional(string) data_type = optional(string, "text") }))` | `{ "app/log-level" = { value = "info" description = "Application log level." } "app/feature-flags" = { type = "StringList" values = ["new-checkout", "dark-mode"] description = "Enabled feature flags." } }` | no |
| `path_prefix` | Hierarchy prefix for every parameter. Null = /&lt;project&gt;/&lt;environment&gt;. | `string` | `null` | no |
| `region` | AWS region to create the parameters in. | `string` | `"us-east-1"` | no |
| `secure_parameters` | Secret values stored as SecureString, by key (&lt;path_prefix&gt;/&lt;key&gt;). Pass them from a secure source (TF_VAR_secure_parameters, a CI secret), never commit them. Values end up in Terraform state: keep state encrypted. For generated passwords prefer security/secrets-manager. | `map(string)` | `{}` | no |
| `secure_parameters_tier` | Tier for SecureString parameters: Standard (free, 4 KB) or Advanced (8 KB, $0.05 per parameter/month). | `string` | `"Standard"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `parameter_arns` | ARNs of the String/StringList parameters by key. |
| `parameter_names` | Names of the String/StringList parameters by key. |
| `path_prefix` | Hierarchy prefix of every parameter. Read them all with: aws ssm get-parameters-by-path --path &lt;prefix&gt; --recursive --with-decryption |
| `read_policy_arn` | IAM policy that reads the hierarchy (null when create_read_policy = false). Attach it to application roles. |
| `secure_parameter_arns` | ARNs of the SecureString parameters by key. Usable as ECS task definition secrets (valueFrom). |
| `secure_parameter_names` | Names of the SecureString parameters by key (values are never output). |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/security/ssm-parameter-store
cp terraform.tfvars.example terraform.tfvars   # set project, owner, parameters
cp backend.tf.example backend.tf                # optional: remote state
export TF_VAR_secure_parameters='{"app/api-key":"change-me"}'   # optional secrets, not in tfvars
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Read the parameters:

```bash
aws ssm get-parameters-by-path --path "$(terraform output -raw path_prefix)" --recursive --with-decryption \
  --query 'Parameters[].[Name,Value]' --output table
```

Wire up other folders:

```bash
terraform output -raw read_policy_arn                          # attach to an EC2 / ECS / Lambda role
terraform output -json secure_parameter_arns                   # ECS container "secrets": [{ name, valueFrom = <arn> }]
cd ../../database/rds && terraform output -raw address         # -> parameters["db/host"].value
cd ../../security/kms && terraform output -raw key_arn         # -> kms_key_arn
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Standard parameters (up to 10,000) | on | $0 |
| Standard throughput API calls | on | $0 |
| Advanced tier | off | $0.05 per parameter |
| Higher throughput setting (account-wide) | off | $0.05 per 10,000 API calls |
| Customer-managed key (`kms_key_arn`) | off | $1 per key + requests |
| **Total (defaults)** | | **$0** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Parameters are deleted immediately (no recovery window). Applications that read them at start-up fail afterwards.
- Detach the read policy from roles in other folders first, or destroy fails with `DeleteConflict`.

## Security notes

- Secrets are SecureString (KMS-encrypted) and never output; the plain map is for non-secret configuration only (checkov `CKV2_AWS_34` is skipped for it on purpose).
- SecureString values are stored in Terraform state: keep state in the encrypted `00-backend` bucket and restrict who can read it. For generated or rotated credentials use `security/secrets-manager`.
- The read policy is scoped to this hierarchy; `kms:Decrypt` works only through SSM (`kms:ViaService`).
- For production: a customer-managed key so you can control who decrypts, separate hierarchies per environment (default), and CloudTrail alerts on `PutParameter` outside CI.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `ParameterAlreadyExists` | A parameter with that name was created outside Terraform | `terraform import 'aws_ssm_parameter.plain["app/log-level"]' /acme/dev/app/log-level` or delete it |
| `ValidationException: Parameter value ... failed to satisfy constraint` | Value does not match `allowed_pattern` | Fix the value or the pattern |
| `AccessDeniedException ... kms:Decrypt` when reading | Role lacks the read policy, or the CMK key policy does not allow the role | Attach `read_policy_arn`; add the role to `usage_principal_arns` in `security/kms` |
| `Invalid for_each argument ... sensitive value` | An older Terraform version | Use Terraform >= 1.10 (the folder unwraps only the key names with `nonsensitive`) |
| `ThrottlingException: Rate exceeded` from apps | Many GetParameter calls at standard throughput (40 TPS) | Cache values in the app, use `GetParametersByPath`, or enable higher throughput |
