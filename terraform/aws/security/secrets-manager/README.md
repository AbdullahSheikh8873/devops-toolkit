# AWS — Secrets Manager secret (`security/secrets-manager`)

A Secrets Manager secret holding a generated password (`random_password`) plus a username, with optional rotation through a Lambda you supply, an example resource policy, a ready-to-attach read policy and a configurable recovery window.

## What this creates

- **Secret** `<project>-<env>/<name>` encrypted with `aws/secretsmanager` (or `kms_key_arn`), optional replicas in `replica_regions`.
- **Secret value** (JSON): `{"username": "<username>", "password": "<generated>", ...extra_fields}` — the layout the AWS database rotation templates expect. The password is 32 characters by default and avoids characters RDS rejects.
- **Optional rotation** when `rotation_lambda_arn` is set: rotation schedule (every 30 days by default) and the `lambda:InvokeFunction` permission for Secrets Manager on this secret only. Terraform then stops managing the value so it does not undo rotations.
- **Optional resource policy** when `reader_principal_arns` is set: named roles (also cross-account) may read the current value; public policies are blocked (`block_public_policy`).
- **IAM read policy** `<project>-<env>-<name>-secret-read` granting `GetSecretValue` on this secret (and `kms:Decrypt` via Secrets Manager when a CMK is used).

## Architecture

```mermaid
flowchart LR
  tf[Terraform<br/>random_password] -->|initial value| secret[(Secret<br/>project-env/name)]
  app[App role<br/>+ read policy] -->|GetSecretValue| secret
  xacct[Readers<br/>resource policy] -.->|optional| secret
  rot[Rotation Lambda<br/>optional] -->|every N days| secret
  secret --> kms[KMS key<br/>aws/secretsmanager or CMK]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with Secrets Manager, IAM (policy) and, for rotation, Lambda permissions.
- No other folder is required.
- Optional: a key from `terraform/aws/security/kms` (required for cross-account readers, because the AWS-managed key cannot be shared).
- Optional rotation: a rotation Lambda, e.g. an AWS template from the Serverless Application Repository (`SecretsManagerRDSPostgreSQLRotationSingleUser`, ...) or your own function from `terraform/aws/compute/lambda`. Its role must be allowed to read and update this secret, and it must reach the target system.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `create_read_policy` | Create an IAM managed policy that reads only this secret, ready to attach to an application role. | `bool` | `true` | no |
| `description` | Secret description. Null = a generated one. | `string` | `null` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `extra_fields` | Extra non-generated fields stored in the secret JSON, e.g. { engine = "postgres", host = "...", port = "5432" } as the AWS database rotation templates expect. username and password always win. | `map(string)` | `{}` | no |
| `kms_key_arn` | Customer-managed KMS key ARN. Null = the AWS-managed aws/secretsmanager key. From security/kms: terraform output -raw key_arn | `string` | `null` | no |
| `name` | Secret role, used in its name: &lt;project&gt;-&lt;env&gt;/&lt;name&gt;. Slashes build a hierarchy, e.g. "db/app". | `string` | `"app-db"` | no |
| `password_length` | Length of the generated password. | `number` | `32` | no |
| `password_override_special` | Special characters allowed in the password. The default leaves out / @ " ' and space, which RDS and many connection strings reject. | `string` | `"!` | no |
| `password_special` | Include special characters (from password_override_special). | `bool` | `true` | no |
| `reader_principal_arns` | Resource policy example: IAM role ARNs (also from other accounts) allowed to read the secret. Cross-account readers also need kms_key_arn, because the AWS-managed key cannot be shared. Empty = no resource policy (IAM only). | `list(string)` | `[]` | no |
| `recovery_window_in_days` | Days the secret can still be restored after terraform destroy: 0 (delete immediately, no recovery) or 7-30. While it is pending deletion the name cannot be reused. | `number` | `7` | no |
| `region` | AWS region to create the secret in. | `string` | `"us-east-1"` | no |
| `replica_regions` | Other regions to replicate the secret to (each replica is billed like a secret). | `list(string)` | `[]` | no |
| `rotate_immediately` | Rotate as soon as rotation is configured (true) or wait for the first scheduled window (false). | `bool` | `false` | no |
| `rotation_days` | Rotate every N days, at most 90 (ignored when rotation_schedule_expression is set). | `number` | `30` | no |
| `rotation_lambda_arn` | ARN of a rotation Lambda (e.g. an AWS rotation template from the Serverless Application Repository). Null = no rotation. The invoke permission for Secrets Manager is created here; the Lambda's own role must allow it to read and update this secret. | `string` | `null` | no |
| `rotation_schedule_expression` | Rotation schedule instead of rotation_days, e.g. "rate(10 days)" or "cron(0 4 ? * SUN *)". | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `username` | Value of the username field stored next to the generated password. | `string` | `"app"` | no |

## Outputs

| Name | Description |
|------|-------------|
| `get_secret_command` | AWS CLI command that prints the secret value (needs secretsmanager:GetSecretValue). |
| `read_policy_arn` | IAM policy that reads only this secret (null when create_read_policy = false). |
| `rotation_enabled` | Whether rotation is configured. |
| `secret_arn` | Secret ARN. Give it to applications (with read_policy_arn on their role) and to rotation Lambdas. |
| `secret_name` | Secret name (&lt;project&gt;-&lt;env&gt;/&lt;name&gt;). |
| `secret_version_id` | Version ID of the value written by Terraform. |
| `username` | Username stored in the secret. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/security/secrets-manager
cp terraform.tfvars.example terraform.tfvars   # set project, owner, name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Read the value (needs `secretsmanager:GetSecretValue`):

```bash
$(terraform output -raw get_secret_command) | jq -r .password
```

Give an application access:

```bash
terraform output -raw read_policy_arn   # attach to the app role, e.g.:
aws iam attach-role-policy --role-name acme-dev-app --policy-arn "$(terraform output -raw read_policy_arn)"
terraform output -raw secret_arn        # -> app config / ECS task "secrets" / Lambda environment
```

Dependency inputs from other folders:

```bash
cd ../kms && terraform output -raw key_arn                         # -> kms_key_arn
cd ../../compute/lambda && terraform output -raw function_arn      # -> rotation_lambda_arn (your own rotation function)
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Secret | on | $0.40 |
| API calls | on | $0.05 per 10,000 |
| Replica (`replica_regions`) | off | $0.40 per region |
| Rotation Lambda | off | Lambda invocations (cents) |
| Customer-managed key (`kms_key_arn`) | off | $1 per key + requests |
| **Total (defaults)** | | **≈ $0.40** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- The secret is **scheduled for deletion** for `recovery_window_in_days` (7 by default) and can be restored with `aws secretsmanager restore-secret --secret-id <name>`. During that time the name cannot be reused.
- To reuse the name immediately: `aws secretsmanager delete-secret --secret-id <name> --force-delete-without-recovery` (irreversible), or set `recovery_window_in_days = 0` and apply before destroying.
- Rotate or revoke the password at the target system (database, API) if it was in use.

## Security notes

- The password never appears in outputs; it lives in state (encrypt the state bucket, as `00-backend` does) and in Secrets Manager.
- The read policy is limited to this one secret; the resource policy blocks public access and older values by staging label.
- Without rotation, Terraform is the source of truth: `terraform apply -replace=random_password.this` generates a new password.
- For production: a customer-managed key, `recovery_window_in_days = 30`, rotation with an AWS rotation template, and CloudTrail alerts on `GetSecretValue` from unexpected principals.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `InvalidRequestException: You can't create this secret because a secret with this name is already scheduled for deletion` | Destroyed earlier, still in the recovery window | `aws secretsmanager restore-secret` and import it, or force-delete it (see Destroy) |
| `AccessDeniedException ... kms:Decrypt` for a cross-account reader | The AWS-managed key cannot be used from other accounts | Use `kms_key_arn` and add the reader role to `usage_principal_arns` in `security/kms` |
| Rotation fails with `Lambda does not have permission` or stays `RotationFailed` | Lambda role cannot read/update the secret or cannot reach the database | Grant the Lambda role `secretsmanager:*SecretValue`, `DescribeSecret`, `UpdateSecretVersionStage`; put it in the VPC with access to the database |
| Database rejects the password | It contains characters the engine does not allow | Adjust `password_override_special` and `terraform apply -replace=random_password.this` |
| `MalformedPolicyDocumentException` on the resource policy | A reader principal does not exist | Create the role first or remove it from `reader_principal_arns` |
