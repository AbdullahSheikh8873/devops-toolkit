# AWS — CloudTrail (`security/cloudtrail`)

A multi-region CloudTrail trail with log file validation, an encrypted and locked-down S3 bucket with the documented bucket policy, delivery to CloudWatch Logs for alerting, and optional S3 data events and Insights.

## What this creates

- **Trail** `<project>-<env>-trail`: all regions, global service events (IAM, STS, CloudFront), management events (read + write), **log file validation** on.
- **S3 bucket** `<project>-<env>-cloudtrail-<suffix>`: block public access, ACLs disabled, versioning, SSE-S3 (or SSE-KMS with `kms_key_arn`), TLS-only, lifecycle (Glacier IR after 90 days, delete after 365 days, old versions after 30 days). The bucket policy only accepts writes from **this trail** (`aws:SourceArn`). Optional deny-delete statement (`deny_log_deletion`).
- **CloudWatch Logs** delivery (default on): log group `/aws/cloudtrail/<trail>` (90 days) and an IAM role that can only write to it.
- **Optional S3 data events** (`enable_s3_data_events`): all buckets except the trail's own, or only `s3_data_event_bucket_arns`; write-only by default.
- **Optional CloudTrail Insights** (`enable_insights`): unusual API call and error rates.

## Architecture

```mermaid
flowchart LR
  api[API calls<br/>all regions] --> trail[CloudTrail trail<br/>multi-region, validation]
  trail -->|log files + digests| s3[(S3 bucket<br/>encrypted, TLS-only<br/>lifecycle 365d)]
  trail -->|events| cwl[(CloudWatch Logs<br/>90 days)]
  cwl --> mf[Metric filters + alarms<br/>monitoring/cloudwatch]
  kms[KMS key<br/>optional] -.-> s3
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with CloudTrail, S3, IAM (role) and CloudWatch Logs permissions.
- No other folder is required.
- Optional SSE-KMS: a key from `terraform/aws/security/kms` with `cloudtrail.amazonaws.com` in `service_principals` (and `logs.<region>.amazonaws.com` if you also set `cloudwatch_kms_key_arn`).
- One multi-region trail per account is usually enough; the first copy of management events is free, **additional trails are billed**. If AWS Organizations already provides an organization trail, you may not need this folder.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `cloudwatch_kms_key_arn` | KMS key ARN for the CloudWatch log group. Its policy must allow logs.&lt;region&gt;.amazonaws.com. Null = AWS-owned key. | `string` | `null` | no |
| `cloudwatch_log_retention_days` | Retention of the CloudWatch log group in days (S3 keeps the long-term copy). | `number` | `90` | no |
| `deny_log_deletion` | Bucket policy that denies DeleteObject for everyone (lifecycle expiry still works). Recommended in production; for stronger protection use S3 Object Lock on a new bucket. | `bool` | `false` | no |
| `enable_cloudwatch_logs` | Also deliver events to a CloudWatch log group (needed for metric filters and alarms, e.g. in monitoring/cloudwatch). | `bool` | `true` | no |
| `enable_insights` | CloudTrail Insights on API call rate and error rate (detects unusual activity; $0.35 per 100,000 events analysed). | `bool` | `false` | no |
| `enable_logging` | Start logging. false keeps the trail but stops recording. | `bool` | `true` | no |
| `enable_s3_data_events` | Record S3 object-level API calls (GetObject, PutObject, DeleteObject). Billed at $0.10 per 100,000 events. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `force_destroy` | Let terraform destroy delete the bucket with all log files. Set false in production. | `bool` | `true` | no |
| `kms_key_arn` | KMS key ARN for SSE-KMS on log files (and the bucket default). The key policy must allow cloudtrail.amazonaws.com (security/kms service_principals). Null = SSE-S3. Readers then also need kms:Decrypt. | `string` | `null` | no |
| `log_expiration_days` | Delete log files after N days. 0 = keep forever. Many standards require 365 days or more. | `number` | `365` | no |
| `log_transition_to_glacier_days` | Move log files to Glacier Instant Retrieval after N days. 0 = never. | `number` | `90` | no |
| `region` | Home region of the trail and its bucket. The trail still records every region. | `string` | `"us-east-1"` | no |
| `s3_data_event_bucket_arns` | Buckets to record data events for, e.g. ["arn:aws:s3:::acme-dev-data-abc123"]. Empty = every bucket except the trail's own. | `list(string)` | `[]` | no |
| `s3_data_events_write_only` | Record only write data events (PutObject, DeleteObject); read events are usually the bulk of the cost. | `bool` | `true` | no |
| `s3_key_prefix` | Optional prefix for log files in the bucket (no leading or trailing slash). | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `bucket_arn` | S3 bucket ARN. |
| `bucket_name` | S3 bucket with the log files (AWSLogs/&lt;account&gt;/CloudTrail/&lt;region&gt;/...). |
| `cloudwatch_log_group_arn` | CloudWatch log group ARN (null when disabled). |
| `cloudwatch_log_group_name` | CloudWatch log group receiving the events (null when disabled). Input for metric filters in monitoring/cloudwatch. |
| `trail_arn` | Trail ARN. |
| `trail_name` | Trail name. |
| `validate_logs_command` | AWS CLI command that verifies log file integrity for the last 24 hours. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/security/cloudtrail
cp terraform.tfvars.example terraform.tfvars   # set project, owner
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Check the trail:

```bash
aws cloudtrail get-trail-status --name "$(terraform output -raw trail_name)" --query IsLogging
aws cloudtrail lookup-events --max-results 5 --query 'Events[].[EventTime,EventName,Username]' --output table
eval "$(terraform output -raw validate_logs_command)"     # digests appear about an hour after the first logs
```

Dependency inputs and consumers:

```bash
cd ../kms && terraform output -raw key_arn                         # -> kms_key_arn
cd ../../storage/s3 && terraform output -raw bucket_arn            # -> s3_data_event_bucket_arns
terraform output -raw cloudwatch_log_group_name                    # -> monitoring/cloudwatch metric filters (e.g. root login, unauthorized calls)
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| First copy of management events | on | $0 |
| S3 storage of log files | on | ≈ $0.02 per GB (usually < 1 GB/month for small accounts) |
| CloudWatch Logs ingestion | on | $0.50 per GB ingested + $0.03 per GB stored |
| S3 data events (`enable_s3_data_events`) | off | $0.10 per 100,000 events |
| Insights (`enable_insights`) | off | $0.35 per 100,000 events analysed |
| Additional trail with management events | — | $2.00 per 100,000 events (if another trail already exists) |
| SSE-KMS (`kms_key_arn`) | off | $1 per key + requests |
| **Total (defaults, small account)** | | **≈ $1–3** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- With `force_destroy = true` (default) the bucket is emptied and deleted together with all audit logs. With `force_destroy = false`, empty the bucket (all versions) first.
- With `deny_log_deletion = true`, the policy is removed before the bucket during destroy, so `force_destroy` still works; manual deletes in the console are denied while the policy exists.
- Download any logs you must keep before destroying.

## Security notes

- Multi-region, global service events and log file validation are on, so tampering with log files is detectable (`aws cloudtrail validate-logs`).
- Only this trail can write to the bucket (`aws:SourceArn`), objects are owned by the bucket owner, public access is blocked and non-TLS requests are denied.
- The CloudWatch role can only write to this trail's log group.
- For production: `kms_key_arn` (SSE-KMS), `deny_log_deletion = true`, `force_destroy = false`, an S3 access-log bucket or S3 Object Lock (needs a new bucket), log retention that matches your compliance rules, and CIS metric filters/alarms (root login, unauthorized API calls, IAM/CloudTrail/KMS changes) on `cloudwatch_log_group_name`. Prefer an organization trail in a dedicated log archive account when you use AWS Organizations.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `InsufficientS3BucketPolicyException` | Trail created before the bucket policy, or a different trail name/region than the policy expects | Apply again (the trail depends on the policy); do not rename the trail outside Terraform |
| `InsufficientEncryptionPolicyException` | The KMS key policy does not allow CloudTrail | Add `cloudtrail.amazonaws.com` to `service_principals` in `security/kms` |
| `InvalidCloudWatchLogsLogGroupArnException` / role errors | Role not yet propagated | Re-run `terraform apply` |
| `TrailAlreadyExistsException` | A trail with the same name exists | Change `project`/`environment` or import it |
| `MaximumNumberOfTrailsExceededException` | 5 trails per region limit | Remove unused trails or use an organization trail |
| Validation reports missing digest files | Digests are delivered hourly | Validate a time range that started more than an hour ago |
