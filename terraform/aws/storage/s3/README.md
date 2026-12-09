# AWS — S3 bucket (`storage/s3`)

A private, encrypted, versioned S3 bucket with a TLS-only bucket policy and lifecycle tiering (STANDARD_IA after 30 days, Glacier after 90 days). An optional static website variant turns it into a public HTTP website.

## What this creates

- **S3 bucket** `<project>-<env>-<name>-<suffix>` (6-hex random suffix, or `bucket_name`), ACLs disabled (`BucketOwnerEnforced`).
- **Block Public Access**: all four settings on. The website variant relaxes only the two policy settings; ACLs stay blocked.
- **Versioning** on (`enable_versioning`).
- **Default encryption**: SSE-S3 (`AES256`, free). `sse_algorithm = "aws:kms"` switches to SSE-KMS with an S3 Bucket Key, using `kms_key_arn` or the AWS-managed `aws/s3` key.
- **Bucket policy**: denies any request without TLS or with TLS older than 1.2.
- **Lifecycle rule** (`lifecycle_rule`, every value is a variable): STANDARD_IA after 30 days, `GLACIER` after 90 days, noncurrent versions expire after 90 days, incomplete multipart uploads are cleaned up after 7 days. Current versions never expire unless `expiration_days` is set.
- Optional **static website** (`enable_website`): website configuration with index/error documents and a public-read bucket policy.

## Architecture

```mermaid
flowchart LR
  app[Apps / IAM roles] -->|HTTPS, TLS 1.2+| bucket[(S3 bucket<br/>private, versioned<br/>SSE-S3 / SSE-KMS)]
  bucket -->|30 days| ia[STANDARD_IA]
  ia -->|90 days| glacier[Glacier]
  visitor((Browser)) -. HTTP, website variant only .-> web[S3 website endpoint] -.-> bucket
  kms[KMS key<br/>optional] -.-> bucket
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with S3 permissions (plus KMS for SSE-KMS).
- No other folder is required. Optional: a customer-managed key from `terraform/aws/security/kms` (Phase 4).
- For a public website over **HTTPS** use `terraform/aws/networking/cloudfront` (private bucket + Origin Access Control) instead of the website variant.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `bucket_name` | Full bucket name, overriding the generated one. Must be globally unique. Null = &lt;project&gt;-&lt;env&gt;-&lt;name&gt;-&lt;random suffix&gt;. | `string` | `null` | no |
| `enable_versioning` | Keep every version of every object (protects against overwrites and deletes). false suspends versioning. | `bool` | `true` | no |
| `enable_website` | Serve the bucket as an S3 static website (HTTP only). Makes every object PUBLICLY READABLE. For HTTPS and a private bucket use networking/cloudfront instead. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `force_destroy` | Let terraform destroy delete the bucket even when it still holds objects (all versions). Set false in production. | `bool` | `true` | no |
| `kms_key_arn` | Customer-managed KMS key for SSE-KMS. Null with aws:kms = the AWS-managed aws/s3 key. Ignored for AES256. From security/kms: terraform output -raw key_arn | `string` | `null` | no |
| `lifecycle_rule` | Storage-class transitions and expiry for objects under prefix ("" = whole bucket). Any *_days set to 0 turns that action off (except abort_incomplete_multipart_days, always &gt;= 1 and applied to the whole bucket). glacier_storage_class: GLACIER_IR, GLACIER (Flexible Retrieval) or DEEP_ARCHIVE. | `object({ enabled = optional(bool, true) prefix = optional(string, "") transition_to_ia_days = optional(number, 30) transition_to_glacier_days = optional(number, 90) glacier_storage_class = optional(string, "GLACIER") expiration_days = optional(number, 0) noncurrent_version_expiration_days = optional(number, 90) abort_incomplete_multipart_days = optional(number, 7) })` | `{}` | no |
| `name` | Bucket role, used in its name: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;-&lt;random suffix&gt;. | `string` | `"data"` | no |
| `region` | AWS region to create the bucket in. | `string` | `"us-east-1"` | no |
| `sse_algorithm` | Default encryption: AES256 (SSE-S3, free), aws:kms (SSE-KMS) or aws:kms:dsse (dual-layer SSE-KMS). | `string` | `"AES256"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `website_error_document` | Error document of the static website. | `string` | `"error.html"` | no |
| `website_index_document` | Index document of the static website. | `string` | `"index.html"` | no |

## Outputs

| Name | Description |
|------|-------------|
| `bucket_arn` | Bucket ARN, for IAM policies (add /* for objects). |
| `bucket_name` | Bucket name. |
| `bucket_regional_domain_name` | Regional domain name of the bucket (S3 REST endpoint over HTTPS). |
| `sse_algorithm` | Default server-side encryption of the bucket. |
| `website_endpoint` | Static website endpoint (HTTP), or null when enable_website = false. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/storage/s3
cp terraform.tfvars.example terraform.tfvars   # set project and owner
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Optional customer-managed key from another folder:

```bash
cd ../../security/kms && terraform output -raw key_arn   # -> kms_key_arn, with sse_algorithm = "aws:kms"
```

Use the bucket:

```bash
BUCKET=$(terraform output -raw bucket_name)
echo hello > hello.txt
aws s3 cp hello.txt "s3://$BUCKET/hello.txt"
aws s3api head-object --bucket "$BUCKET" --key hello.txt --query '{SSE:ServerSideEncryption,Version:VersionId}'
aws s3api get-bucket-lifecycle-configuration --bucket "$BUCKET"
```

Static website variant (`enable_website = true`):

```bash
aws s3 cp ./site/ "s3://$BUCKET/" --recursive
curl -i "$(terraform output -raw website_endpoint)"
```

### Replication note

Cross-region replication (CRR) is not built in: it doubles storage and adds transfer cost. To add it, create a versioned bucket in a second region (a second copy of this folder with another `region`), an IAM role that S3 can assume with `s3:GetObjectVersionForReplication` / `s3:ReplicateObject` permissions, and an `aws_s3_bucket_replication_configuration` on this bucket. SSE-KMS objects also need `source_selection_criteria` and the destination key. Same-region replication (SRR) works the same way.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| S3 Standard storage | on | $0.023 per GB |
| STANDARD_IA storage (after 30 days) | on | $0.0125 per GB, + $0.01 per GB retrieved, 30-day minimum |
| Glacier Flexible Retrieval (after 90 days) | on | $0.0036 per GB, 90-day minimum, retrieval billed |
| Requests | on | $0.005 per 1,000 PUT, $0.0004 per 1,000 GET |
| Lifecycle transitions | on | $0.01 per 1,000 (IA), $0.03-0.05 per 1,000 (Glacier) |
| SSE-KMS (`sse_algorithm = "aws:kms"`) | off | $1 per customer-managed key + $0.03 per 10,000 requests (Bucket Key keeps this low) |
| **Total (defaults, 10 GB)** | | **≈ $0.25** |

Objects under 128 KB are not moved to STANDARD_IA or Glacier by default (S3 skips them, because per-object fees would cost more than the storage saved).

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- With `force_destroy = true` (default) Terraform deletes every object and version first. With `false`, empty the bucket (including versions) before destroying, e.g. in the console with **Empty**, or `aws s3 rm s3://<bucket> --recursive` plus deleting old versions.
- Objects already moved to Glacier are billed for their minimum storage duration even when deleted early.

## Security notes

- Private by default: all Block Public Access settings on, ACLs disabled, and a bucket policy that rejects plain HTTP and TLS < 1.2.
- Encrypted at rest with SSE-S3; switch to SSE-KMS with a customer-managed key when you need key-level access control and CloudTrail records of key use.
- Versioning protects against accidental overwrites and deletes; noncurrent versions expire after 90 days.
- The website variant makes **every object public** and serves it over HTTP. Use it only for public static content; prefer `networking/cloudfront` for HTTPS and a private bucket.
- For production: `force_destroy = false`, server access logs or CloudTrail S3 data events (`security/cloudtrail`), optional replication (see the note above), and S3 Object Lock for compliance data.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `BucketAlreadyExists` | `bucket_name` is taken in another account | Leave `bucket_name` null to get a random suffix, or choose another name |
| `AccessDenied` on `PutBucketPolicy` with the website variant | Account-level Block Public Access is on | Turn off account-level BPA for public policies (`aws s3control put-public-access-block`), or use `networking/cloudfront` |
| `'Days' in the Transition action for StorageClass 'GLACIER' must be 30 days more than ...` | Glacier transition too close to the IA transition | Keep `transition_to_glacier_days >= transition_to_ia_days + 30` (the variable validation checks this) |
| `BucketNotEmpty` on destroy | `force_destroy = false` and the bucket still holds objects or versions | Empty the bucket (all versions) and retry |
| `403 Forbidden` from the website endpoint | Objects encrypted with SSE-KMS, or the object does not exist | Keep `sse_algorithm = "AES256"` for the website variant; check the key and `website_index_document` |
| `aws:SecureTransport` denies a tool | The client uses plain HTTP | Use HTTPS endpoints (the AWS CLI and SDKs do by default) |
