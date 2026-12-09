# AWS — DynamoDB table (`database/dynamodb`)

An on-demand DynamoDB table with configurable partition / sort keys, optional global secondary indexes, point-in-time recovery, encryption, TTL and optional DynamoDB Streams.

## What this creates

- **DynamoDB table** `<project>-<env>-<name>` with partition key `pk` and sort key `sk` (both strings, configurable), **on-demand** billing (`PAY_PER_REQUEST`; `PROVISIONED` optional).
- **Global secondary indexes** from `global_secondary_indexes` (none by default; the example tfvars adds `gsi1` on `customer_id` / `created_at`). Only key attributes are declared, as DynamoDB requires.
- **Point-in-time recovery** on, 35-day window.
- **Encryption at rest** with the AWS-managed `aws/dynamodb` key, or a customer-managed key (`kms_key_arn`).
- **TTL** on the `expires_at` attribute (epoch seconds): expired items are deleted for free.
- Optional **DynamoDB Streams** (`stream_view_type`) for Lambda consumers, and **deletion protection** (`deletion_protection`).

## Architecture

```mermaid
flowchart LR
  app[App / Lambda<br/>IAM role] -->|GetItem, Query, PutItem| table[(DynamoDB table<br/>pk / sk, on-demand)]
  app -->|Query| gsi[GSI gsi1<br/>customer_id / created_at]
  gsi -. projected from .- table
  table --> pitr[(PITR backups<br/>35 days)]
  table -. stream_view_type .-> stream[DynamoDB Stream] -.-> fn[Lambda consumer]
  table -->|expires_at| ttl[TTL deletes]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with DynamoDB permissions (plus KMS for a customer-managed key).
- No other folder is required: DynamoDB is a regional service reached over HTTPS. Apps in private subnets without a NAT Gateway use the DynamoDB gateway endpoint (add it next to the S3 endpoint in `foundation/vpc`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `billing_mode` | PAY_PER_REQUEST (on-demand, pay per request, nothing when idle) or PROVISIONED (fixed read/write capacity units). | `string` | `"PAY_PER_REQUEST"` | no |
| `deletion_protection` | Block deletion of the table. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `global_secondary_indexes` | Global secondary indexes by name. An attribute used by both the table and an index must have the same type. read/write_capacity apply only with billing_mode = PROVISIONED. | `map(object({ hash_key = string hash_key_type = optional(string, "S") range_key = optional(string) range_key_type = optional(string, "S") projection_type = optional(string, "ALL") non_key_attributes = optional(list(string), []) read_capacity = optional(number, 5) write_capacity = optional(number, 5) }))` | `{}` | no |
| `hash_key` | Partition key attribute name. | `string` | `"pk"` | no |
| `hash_key_type` | Partition key type: S (string), N (number) or B (binary). | `string` | `"S"` | no |
| `kms_key_arn` | Customer-managed KMS key for encryption at rest. Null = the AWS-managed aws/dynamodb key. From security/kms: terraform output -raw key_arn | `string` | `null` | no |
| `name` | Table role, used in its name: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"items"` | no |
| `point_in_time_recovery_days` | Continuous backups (PITR): restore to any second in the last N days. | `number` | `35` | no |
| `range_key` | Sort key attribute name. Null = partition key only. | `string` | `"sk"` | no |
| `range_key_type` | Sort key type: S, N or B. | `string` | `"S"` | no |
| `read_capacity` | Read capacity units of the table with billing_mode = PROVISIONED (25 RCU are free tier). | `number` | `5` | no |
| `region` | AWS region to create the table in. | `string` | `"us-east-1"` | no |
| `stream_view_type` | DynamoDB Streams record content: KEYS_ONLY, NEW_IMAGE, OLD_IMAGE or NEW_AND_OLD_IMAGES. Null = streams off. | `string` | `null` | no |
| `table_class` | STANDARD, or STANDARD_INFREQUENT_ACCESS (60% cheaper storage, 25% more per request) for large, rarely read tables. | `string` | `"STANDARD"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `ttl_attribute` | Attribute holding an epoch-seconds expiry time; DynamoDB deletes expired items for free. Null = TTL off. | `string` | `"expires_at"` | no |
| `write_capacity` | Write capacity units of the table with billing_mode = PROVISIONED (25 WCU are free tier). | `number` | `5` | no |

## Outputs

| Name | Description |
|------|-------------|
| `global_secondary_index_names` | Names of the global secondary indexes. |
| `hash_key` | Partition key attribute name. |
| `range_key` | Sort key attribute name (null when the table has no sort key). |
| `stream_arn` | DynamoDB Streams ARN, for a Lambda event source mapping (null when streams are off). |
| `table_arn` | Table ARN, for IAM policies (add /index/* for the indexes). |
| `table_name` | Table name, for the app configuration. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/database/dynamodb
cp terraform.tfvars.example terraform.tfvars   # set project, owner, keys and indexes
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Write and query items:

```bash
TABLE=$(terraform output -raw table_name)
aws dynamodb put-item --table-name "$TABLE" --item '{
  "pk": {"S": "ORDER#1001"}, "sk": {"S": "META"},
  "customer_id": {"S": "CUST#42"}, "created_at": {"S": "2026-12-10T09:00:00Z"},
  "expires_at": {"N": "'"$(date -d '+30 days' +%s)"'"}}'
aws dynamodb query --table-name "$TABLE" --index-name gsi1 \
  --key-condition-expression "customer_id = :c" \
  --expression-attribute-values '{":c": {"S": "CUST#42"}}' --no-scan-index-forward
```

Give an app access: an IAM policy with `dynamodb:GetItem`, `PutItem`, `UpdateItem`, `DeleteItem`, `Query` on `table_arn` and `"${table_arn}/index/*"`. A stream consumer: `aws_lambda_event_source_mapping` with `event_source_arn = stream_arn`.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| On-demand writes | on | $0.625 per million write request units |
| On-demand reads | on | $0.125 per million read request units |
| Storage | on | $0.25 per GB (first 25 GB free) |
| Point-in-time recovery | on | $0.20 per GB |
| GSIs | example | each index adds its own writes and storage |
| Streams (`stream_view_type`) | off | $0.02 per 100,000 read requests (free for Lambda triggers) |
| Provisioned mode, 5 RCU + 5 WCU | off | ~$2.90 (25 RCU/WCU free tier) |
| **Total (defaults, idle or light use)** | | **≈ $0-1** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- If `deletion_protection = true`, set it to `false` and apply first.
- PITR backups are deleted with the table. On-demand backups (`aws dynamodb create-backup`) are not managed here and stay until you delete them.

## Security notes

- Encrypted at rest; all API calls use HTTPS. Use a customer-managed key (`kms_key_arn`) to control and audit key use per table.
- Access is IAM only: grant least-privilege actions on `table_arn` and its indexes, and use `dynamodb:LeadingKeys` conditions for per-tenant access.
- PITR protects against accidental writes and deletes (restore to a new table).
- For production: `deletion_protection = true`, a customer-managed key, CloudTrail data events for the table if you need item-level audit, and AWS Backup for long-term or cross-region copies.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `ValidationException: One or more parameter values were invalid: Missing the key ...` | Item without the partition (or sort) key | Every item needs `pk` (and `sk` when `range_key` is set) |
| `Cannot update attribute ... This attribute is part of an index key` / attribute type conflict | Same attribute name with different types in the table and an index | Use one type per attribute name across the table and `global_secondary_indexes` |
| `LimitExceededException: Subscriber limit exceeded: Only 1 online index can be created or deleted simultaneously` | Several GSIs added or removed in one apply | Add or remove one index per apply |
| `ProvisionedThroughputExceededException` | `PROVISIONED` capacity too low | Raise `read_capacity` / `write_capacity`, or use `PAY_PER_REQUEST` |
| `ResourceInUseException` on apply | Table is still updating (index backfill, PITR) | Wait until the table is `ACTIVE` and apply again |
| Changing `hash_key` / `range_key` replaces the table | Key schema is immutable | Create a new table and migrate (export to S3 / import) |
