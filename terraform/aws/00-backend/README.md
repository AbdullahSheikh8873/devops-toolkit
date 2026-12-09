# AWS — Terraform remote state backend (`00-backend`)

Bootstraps the S3 bucket that stores Terraform state for every other AWS folder in this repo. Apply it once per account (or per environment) before anything else that uses remote state.

## What this creates

- **S3 bucket** `<project>-<env>-tfstate-<random>` for state files:
  - versioning enabled, so every state change can be rolled back
  - SSE-KMS with a dedicated, auto-rotating KMS key and S3 Bucket Keys (or SSE-S3 via `sse_algorithm = "AES256"`)
  - all public access blocked, ACLs disabled (`BucketOwnerEnforced`)
  - bucket policy that denies non-TLS requests and TLS < 1.2
  - lifecycle rule: old state versions expire after 90 days (the 10 newest are always kept), incomplete uploads are aborted after 7 days
- **KMS key + alias** `alias/<project>-<env>-tfstate` (skipped when you pass `kms_key_arn` or use SSE-S3)
- **Optional DynamoDB lock table** `<project>-<env>-tfstate-lock` (`create_dynamodb_lock_table = true`) for Terraform < 1.10. Newer Terraform uses **S3 native locking** (`use_lockfile = true`), so the table is off by default.
- Outputs a ready-to-paste `backend` block and a least-privilege IAM policy for the state.

This folder itself uses **local state** (it cannot store its state in a bucket that does not exist yet).

## Architecture

```mermaid
flowchart LR
  dev[Engineer / CI<br/>terraform init] -->|TLS 1.2+| s3[(S3 state bucket<br/>versioned, private)]
  s3 -->|SSE-KMS| kms[KMS key<br/>rotation on]
  dev -. "use_lockfile = true<br/>(.tflock object)" .-> s3
  dev -. "Terraform < 1.10 only" .-> ddb[(DynamoDB lock table<br/>optional)]
```

## Prerequisites

- Terraform >= 1.10 and AWS CLI v2, credentials for the target account (`aws sts get-caller-identity` works).
- Permissions to create S3 buckets, KMS keys and (optionally) DynamoDB tables.
- Recommended order for a new account: **`foundation/billing-budgets` first** (cost alerts), then this folder, then everything else.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `bucket_name` | Exact state bucket name. Leave null to use "&lt;project&gt;-&lt;environment&gt;-tfstate-&lt;random suffix&gt;" (bucket names are global). | `string` | `null` | no |
| `create_dynamodb_lock_table` | Create a DynamoDB table for state locking. Only needed for Terraform &lt; 1.10; newer versions use S3 native locking (use_lockfile = true). | `bool` | `false` | no |
| `dynamodb_deletion_protection` | Enable deletion protection on the DynamoDB lock table. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `force_destroy` | Allow `terraform destroy` to delete the bucket even when it still contains state files. Keep false outside practice accounts. | `bool` | `false` | no |
| `kms_deletion_window_in_days` | Waiting period before the created KMS key is deleted after destroy. | `number` | `30` | no |
| `kms_key_arn` | Existing KMS key ARN for SSE-KMS. Leave null to create a dedicated key (only used when sse_algorithm = "aws:kms"). | `string` | `null` | no |
| `noncurrent_version_expiration_days` | Days after which old (noncurrent) state versions are deleted. | `number` | `90` | no |
| `noncurrent_versions_to_keep` | Number of most recent noncurrent state versions always kept, regardless of age. | `number` | `10` | no |
| `region` | AWS region for the state bucket (and optional lock table). | `string` | `"us-east-1"` | no |
| `sse_algorithm` | Server-side encryption for the state bucket: "aws:kms" (SSE-KMS, recommended) or "AES256" (SSE-S3, no KMS cost). | `string` | `"aws:kms"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `backend_config_example` | Ready-to-paste backend block. Replace the key with "&lt;cloud&gt;/&lt;category&gt;/&lt;service&gt;/terraform.tfstate". |
| `dynamodb_lock_table_name` | Name of the optional DynamoDB lock table (null unless create_dynamodb_lock_table = true). |
| `kms_key_arn` | ARN of the KMS key encrypting state (null when sse_algorithm = "AES256"). |
| `region` | Region of the state bucket. Use it as `region` in every backend.tf. |
| `state_access_policy_json` | Least-privilege IAM policy JSON for principals that run Terraform with this backend. |
| `state_bucket_arn` | ARN of the Terraform state bucket. |
| `state_bucket_name` | Name of the S3 bucket that stores Terraform state. Use it as `bucket` in every backend.tf. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/00-backend
cp terraform.tfvars.example terraform.tfvars   # set project and owner
terraform init
terraform plan -out tfplan
terraform apply tfplan

terraform output state_bucket_name
terraform output -raw backend_config_example   # paste into other folders' backend.tf
```

### Bootstrap order

1. Apply this folder with local state (above). Keep `terraform.tfstate` safe; it is gitignored.
2. In every other folder: `cp backend.tf.example backend.tf`, set `bucket` to `state_bucket_name` and a unique `key`, then `terraform init`.
3. Optional: move this folder's own state into the bucket — see `backend.tf.example` (`terraform init -migrate-state`).

### Backend block for every other folder

```hcl
terraform {
  backend "s3" {
    bucket       = "<state_bucket_name>"                   # terraform output -raw state_bucket_name
    key          = "aws/foundation/vpc/terraform.tfstate"  # <cloud>/<category>/<service>/terraform.tfstate
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true                                    # S3 native locking, Terraform >= 1.10
    # kms_key_id   = "<kms_key_arn>"                       # encrypt state with the state KMS key
    # dynamodb_table = "<project>-<env>-tfstate-lock"      # only for Terraform < 1.10, instead of use_lockfile
  }
}
```

Grant CI/CD roles access with the `state_access_policy_json` output.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| S3 storage + requests (state files are KB-sized) | on | < $0.10 |
| KMS customer-managed key | on (`sse_algorithm = "aws:kms"`) | $1.00 + ~$0.03 per 10k requests (Bucket Keys keep this tiny) |
| DynamoDB lock table, on-demand | off | ~$0 (pennies of requests); PITR ~$0.20/GB |
| **Total (defaults)** | | **≈ $1** (≈ $0.10 with `AES256`) |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

Destroy this folder **last**, after every folder that stores state in it.

```bash
terraform destroy
```

- With `force_destroy = false` (default) destroy fails while the bucket contains state or old versions. Either set `force_destroy = true` and `terraform apply` first, or empty the bucket (all versions) in the S3 console.
- The KMS key is scheduled for deletion (7–30 days, `kms_deletion_window_in_days`), not deleted immediately. Cancel with `aws kms cancel-key-deletion` if needed.

## Security notes

- Secure by default: private bucket, ACLs disabled, TLS-only (1.2+), SSE-KMS with key rotation, versioning.
- State can contain secrets (passwords, keys). Restrict access to the bucket and the KMS key to the people and roles that run Terraform; use `state_access_policy_json`.
- For production: keep `force_destroy = false`, consider S3 access logging to a separate log bucket and cross-region replication of the bucket.
- The KMS key policy delegates to IAM in this account (AWS default). Tighten it if your organization requires key-level admin separation.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `BucketAlreadyExists` | Bucket names are global; `bucket_name` is taken | Leave `bucket_name = null` (random suffix) or pick another name |
| `BucketNotEmpty` on destroy | State files/versions still in the bucket | Set `force_destroy = true` and apply, or empty all versions manually |
| `Error acquiring the state lock` in other folders | A previous run crashed and left a `.tflock` object | `terraform force-unlock <LOCK_ID>` once you are sure no run is active |
| `Unsupported argument "use_lockfile"` | Terraform < 1.10 | Upgrade Terraform, or create the DynamoDB table and use `dynamodb_table` |
| `AccessDenied ... kms:GenerateDataKey` | Caller lacks KMS permissions on the state key | Attach `state_access_policy_json` (or equivalent) to the caller |
