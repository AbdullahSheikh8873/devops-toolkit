# AWS — KMS customer-managed key (`security/kms`)

A symmetric customer-managed KMS key with automatic rotation, an alias and an explicit key policy that separates key administrators, key users and AWS services. Use it wherever another folder accepts `kms_key_arn` / `kms_key_id`.

## What this creates

- **KMS key** (symmetric, `ENCRYPT_DECRYPT`) with automatic rotation every `rotation_period_in_days` (365 by default) and a 7-day deletion window.
- **Alias** `alias/<project>-<env>-<name>` plus optional `additional_aliases`.
- **Key policy**:
  - account root: full access, so IAM policies in this account work and the key can never become unmanageable (AWS default);
  - `admin_principal_arns`: manage the key (rotate, disable, schedule deletion, tag) but not encrypt/decrypt;
  - `usage_principal_arns`: encrypt, decrypt, generate data keys, and create grants only for AWS resources (EBS, RDS, ...);
  - `service_principals`: AWS services (SNS, EventBridge, CloudWatch alarms, CloudTrail, ...) on behalf of this account only (`aws:SourceAccount`); CloudWatch Logs is limited to log groups of this account and region (encryption context).

## Architecture

```mermaid
flowchart LR
  admins[Key administrators] -->|manage, no crypto| key((KMS key<br/>rotation on))
  users[Key users<br/>roles] -->|Encrypt / Decrypt / grants| key
  svc[AWS services<br/>SNS, Events, CloudTrail, Logs] -->|on behalf of this account| key
  alias[alias/project-env-name] --> key
  key --> data[(S3, SNS, SQS, RDS,<br/>Secrets, log groups)]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with `kms:*` on keys and `iam:GetRole`-level read access for the principals you list.
- No other folder is required. The principal ARNs come from `foundation/iam` (roles) or other folders' role outputs.
- Every principal ARN must exist when you apply: KMS rejects key policies with unknown principals.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `additional_aliases` | Extra alias names without the alias/ prefix, e.g. ["acme-dev-logs"]. | `list(string)` | `[]` | no |
| `admin_principal_arns` | IAM role/user ARNs that may manage the key (but not use it to encrypt or decrypt). Empty = managed only through IAM policies in this account. | `list(string)` | `[]` | no |
| `deletion_window_in_days` | Waiting period (7-30 days) between terraform destroy and the real deletion of the key. Data encrypted with the key is unreadable once it is deleted. | `number` | `7` | no |
| `description` | Key description. Null = "&lt;project&gt;-&lt;env&gt; &lt;name&gt; customer-managed key". | `string` | `null` | no |
| `enable_key_rotation` | Rotate the key material automatically. Old material stays available for decryption, so rotation never breaks existing data. | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `multi_region` | Create a multi-Region primary key (replicas are created separately with aws_kms_replica_key). Cannot be changed after creation. | `bool` | `false` | no |
| `name` | Key role, used in the alias: alias/&lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"app"` | no |
| `region` | AWS region to create the key in. A key can only encrypt data in its own region (unless multi_region = true). | `string` | `"us-east-1"` | no |
| `rotation_period_in_days` | Days between automatic rotations (90-2560). | `number` | `365` | no |
| `service_principals` | AWS services that may use the key on behalf of this account, e.g. ["sns.amazonaws.com", "events.amazonaws.com", "cloudwatch.amazonaws.com", "cloudtrail.amazonaws.com", "logs.us-east-1.amazonaws.com"]. CloudWatch Logs must be the regional principal of this key's region. | `list(string)` | `[]` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `usage_principal_arns` | IAM role/user ARNs that may encrypt, decrypt and create grants for AWS resources (EBS, RDS, ...). May include other accounts' roles for cross-account use. | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
|------|-------------|
| `additional_alias_names` | Extra alias names. |
| `alias_arn` | Primary alias ARN. |
| `alias_name` | Primary alias name (alias/&lt;project&gt;-&lt;env&gt;-&lt;name&gt;). |
| `key_arn` | Key ARN. Input kms_key_arn / kms_key_id for s3, sns, sqs, rds, secrets-manager, ssm-parameter-store, cloudtrail, cloudwatch (log groups), codepipeline and more. |
| `key_id` | Key ID. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/security/kms
cp terraform.tfvars.example terraform.tfvars   # set project, owner, principals
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Use the key in other folders:

```bash
terraform output -raw key_arn      # -> kms_key_arn / kms_key_id in s3, sns, sqs, rds, secrets-manager, cloudtrail, ...
terraform output -raw alias_name   # human-friendly name for the console and CLI
```

Get role ARNs for the key policy:

```bash
cd ../../foundation/iam && terraform output -raw ec2_instance_role_arn
aws iam get-role --role-name <role> --query Role.Arn --output text
```

Quick test (with credentials of a key user):

```bash
aws kms encrypt --key-id "$(terraform output -raw alias_name)" --plaintext "$(echo -n hello | base64)" \
  --query CiphertextBlob --output text
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Customer-managed key | on | $1.00 |
| Automatic rotation | on | +$1.00 for each of the first two rotations (then capped), billed per stored key version |
| Requests | on | $0.03 per 10,000 (free tier: 20,000/month) |
| Multi-Region replica keys | off | $1.00 per replica |
| **Total (defaults)** | | **≈ $1–3** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- The key is **scheduled for deletion** after `deletion_window_in_days` (7 by default), not deleted at once. Cancel during the window with `aws kms cancel-key-deletion --key-id <id>` (then `aws kms enable-key`).
- Once deleted, anything still encrypted with the key (S3 objects, snapshots, secrets) is lost. Re-encrypt or delete that data first.
- Remove the key ARN from the other folders' tfvars before destroying.

## Security notes

- Rotation is on and the key policy separates administration from usage; nobody outside this account can use the key unless you list their role in `usage_principal_arns`.
- Service access requires `aws:SourceAccount` = this account, which blocks confused-deputy use from other accounts.
- The account-root statement means IAM policies in this account can also grant key use. For strict separation, remove `kms:*` from IAM admin policies or add an SCP.
- For production: `deletion_window_in_days = 30`, list explicit `admin_principal_arns`, alert on `ScheduleKeyDeletion` and `DisableKey` (CloudTrail + `monitoring/cloudwatch` metric filter).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `MalformedPolicyDocumentException: Policy contains a statement with one or more invalid principals` | A principal ARN does not exist (yet) or has a typo | Create the role first, or remove it from the list |
| `AccessDeniedException` when a service (SNS, CloudTrail) uses the key | The service is not in `service_principals` | Add it, e.g. `cloudtrail.amazonaws.com`, and apply |
| CloudWatch log group creation fails with `The specified KMS key does not exist or is not allowed to be used` | Missing or wrong regional Logs principal | Add `logs.<region>.amazonaws.com` for this key's region |
| `AlreadyExistsException: An alias with the name ... already exists` | Alias left over from another stack | Change `name`, or delete the old alias |
| `KMSInvalidStateException` after destroy | Key is pending deletion | `aws kms cancel-key-deletion` to restore it, or wait for the window to pass |
