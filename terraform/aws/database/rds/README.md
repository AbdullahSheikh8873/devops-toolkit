# AWS — RDS database (`database/rds`)

A private Amazon RDS instance running PostgreSQL or MySQL on `db.t4g.micro`, encrypted, with the master password generated and stored in Secrets Manager by RDS, TLS enforced, automated backups and logs in CloudWatch. Multi-AZ, Performance Insights and Enhanced Monitoring are toggles.

## What this creates

- **DB instance** `<project>-<env>-<engine>` (`engine` = `postgres` 17 by default, or `mysql` 8.4), `db.t4g.micro`, 20 GiB gp3, encrypted with `aws/rds` or `kms_key_arn`, **not publicly accessible**, IAM database authentication on, CA `rds-ca-rsa2048-g1`.
- **Master password** managed by RDS (`manage_master_user_password`): generated, stored and rotated in a Secrets Manager secret; it never appears in Terraform state.
- **DB subnet group** from `subnet_ids` (database subnets in 2+ AZs).
- **Parameter group** for the engine family with secure defaults: TLS required (`rds.force_ssl` / `require_secure_transport`) and slow queries (> 1 s) logged. `parameters` adds or overrides values.
- **Automated backups** for 7 days (point-in-time restore), tags copied to snapshots, minor versions auto-upgraded in the maintenance window.
- **CloudWatch log groups** for the exported logs (`postgresql`, or `error` + `slowquery`) with 14-day retention.
- Toggles: **Multi-AZ** (`multi_az`), **Performance Insights** (`enable_performance_insights`), **Enhanced Monitoring** (`monitoring_interval`, with its IAM role), **storage autoscaling** (`max_allocated_storage`), `deletion_protection`, `skip_final_snapshot`.

## Architecture

```mermaid
flowchart LR
  app[App in private subnet<br/>app security group] -->|TLS 5432 / 3306| db[(RDS instance<br/>db.t4g.micro, encrypted)]
  db -. multi_az .-> standby[(Standby<br/>other AZ)]
  sm[Secrets Manager<br/>master password] -.->|read by app| app
  db --> logs[CloudWatch Logs<br/>14 days]
  db --> backups[(Automated backups<br/>7 days)]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with RDS, Secrets Manager, CloudWatch Logs and IAM permissions.
- Apply first: `terraform/aws/foundation/vpc` (`database_subnet_ids`, 2+ AZs) and `terraform/aws/foundation/security-groups` (`database_security_group_id`; set its engine port to match `engine`).
- A client inside the VPC to connect (EC2 from `compute/ec2` via SSM, ECS task, Lambda in the VPC). The database has no public endpoint.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `security_group_ids` | Security groups of the database (engine port from the app security group only). From foundation/security-groups: terraform output -raw database_security_group_id | `list(string)` | n/a | yes |
| `subnet_ids` | Database subnets in at least two AZs (RDS requires two even for Single-AZ). From foundation/vpc: terraform output -json database_subnet_ids | `list(string)` | n/a | yes |
| `allocated_storage` | Initial storage in GiB (gp3). | `number` | `20` | no |
| `apply_immediately` | Apply modifications now instead of in the next maintenance window (may restart the instance). | `bool` | `false` | no |
| `backup_retention_period` | Days of automated backups (point-in-time restore window). Backup storage up to the database size is free. | `number` | `7` | no |
| `backup_window` | Daily UTC window for automated backups (hh24:mi-hh24:mi, at least 30 minutes, not overlapping maintenance_window). | `string` | `"03:00-04:00"` | no |
| `cloudwatch_logs_exports` | Database logs to publish to CloudWatch Logs. Null = postgresql (postgres) or error + slowquery (mysql). | `list(string)` | `null` | no |
| `db_name` | Name of the initial database. | `string` | `"app"` | no |
| `deletion_protection` | Block deletion of the instance. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `enable_performance_insights` | Performance Insights (query-level load analysis). 7 days of history are free. MySQL on db.t4g.micro/small does not support it. | `bool` | `false` | no |
| `engine` | Database engine: postgres or mysql. | `string` | `"postgres"` | no |
| `engine_version` | Engine version. A major version ("17", "8.4") lets RDS pick the latest minor and auto-upgrade it. Null = postgres 17 / mysql 8.4. | `string` | `null` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `instance_class` | Instance class. db.t4g.micro is the cheapest Graviton class (free-tier eligible in new accounts). | `string` | `"db.t4g.micro"` | no |
| `kms_key_arn` | Customer-managed KMS key for storage, snapshots and Performance Insights. Null = the AWS-managed aws/rds key. Fixed at creation. From security/kms: terraform output -raw key_arn | `string` | `null` | no |
| `log_retention_days` | Retention of the exported database log groups, in days. | `number` | `14` | no |
| `maintenance_window` | Weekly UTC maintenance window (ddd:hh24:mi-ddd:hh24:mi). | `string` | `"sun:04:30-sun:05:30"` | no |
| `master_user_secret_kms_key_arn` | KMS key for the Secrets Manager secret holding the master password. Null = the aws/secretsmanager key. | `string` | `null` | no |
| `max_allocated_storage` | Storage autoscaling ceiling in GiB. 0 = autoscaling off. | `number` | `0` | no |
| `monitoring_interval` | Enhanced Monitoring interval in seconds (OS metrics, billed as CloudWatch Logs). 0 = off. | `number` | `0` | no |
| `multi_az` | Standby replica in a second AZ with automatic failover. Doubles the instance and storage cost. | `bool` | `false` | no |
| `parameters` | Extra DB parameters, merged over the folder defaults (TLS enforced, slow-query logging). apply_method: immediate (dynamic parameters only) or pending-reboot. | `list(object({ name = string value = string apply_method = optional(string, "pending-reboot") }))` | `[]` | no |
| `performance_insights_retention_period` | Performance Insights retention in days: 7 (free) or a multiple of 31 up to 731. | `number` | `7` | no |
| `port` | Listener port. Null = engine default (5432 postgres, 3306 mysql). | `number` | `null` | no |
| `region` | AWS region to create the database in. | `string` | `"us-east-1"` | no |
| `skip_final_snapshot` | Delete without a final snapshot. true for easy cleanup; set false in production. | `bool` | `true` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `username` | Master user name. Its password is generated and rotated by RDS in Secrets Manager. | `string` | `"dbadmin"` | no |

## Outputs

| Name | Description |
|------|-------------|
| `address` | Host name of the database. |
| `db_instance_arn` | DB instance ARN. |
| `db_instance_identifier` | DB instance identifier. Input for monitoring/cloudwatch (DBInstanceIdentifier dimension). |
| `db_name` | Initial database name. |
| `db_subnet_group_name` | DB subnet group name. |
| `endpoint` | Connection endpoint (host:port). |
| `engine_version_actual` | Running engine version (major.minor). |
| `log_group_names` | CloudWatch log groups receiving the exported database logs. |
| `master_user_secret_arn` | Secrets Manager secret with the master password (JSON keys username, password). Grant secretsmanager:GetSecretValue on it to apps. |
| `master_username` | Master user name. |
| `parameter_group_name` | DB parameter group name. |
| `port` | Listener port. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/database/rds
cp terraform.tfvars.example terraform.tfvars   # set project, owner, subnet_ids, security_group_ids
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan                          # ~5-10 minutes
```

Get the inputs from the other folders:

```bash
cd ../../foundation/vpc && terraform output -json database_subnet_ids
cd ../security-groups   && terraform output -raw database_security_group_id
```

Connect from a host in the VPC (password from Secrets Manager, TLS required):

```bash
SECRET=$(terraform output -raw master_user_secret_arn)
export PGPASSWORD=$(aws secretsmanager get-secret-value --secret-id "$SECRET" --query SecretString --output text | jq -r .password)
psql "host=$(terraform output -raw address) port=$(terraform output -raw port) dbname=app user=dbadmin sslmode=require"
# MySQL: mysql -h <address> -u dbadmin -p --ssl-mode=REQUIRED app
```

Apps read the same secret at runtime: grant `secretsmanager:GetSecretValue` on `master_user_secret_arn` (or create a dedicated app user in the database).

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| db.t4g.micro Single-AZ ($0.016/h) | on | $11.68 |
| gp3 storage ($0.115 per GB) | 20 GiB | $2.30 |
| Automated backups up to the DB size | on | $0 (then $0.095 per GB) |
| Secrets Manager secret (RDS-managed) | on | $0.40 |
| CloudWatch Logs (slow queries, errors) | on | ~$0.10 for light use |
| Multi-AZ (`multi_az = true`) | off | +$11.68 instance + $2.30 storage |
| Performance Insights, 7 days | off | $0 |
| Enhanced Monitoring 60 s (`monitoring_interval = 60`) | off | ~$0.50 (CloudWatch Logs) |
| **Total (defaults)** | | **≈ $14.50** |

New accounts on the AWS Free Tier get 750 hours/month of db.t4g.micro and 20 GB for 12 months (or credits under the 2025+ free plan).

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- If `deletion_protection = true`, set it to `false` and apply first.
- With `skip_final_snapshot = false` a final snapshot `<identifier>-final-<timestamp>` is kept and billed until you delete it: `aws rds delete-db-snapshot --db-snapshot-identifier <id>`.
- Automated backups are deleted with the instance. The RDS-managed secret is deleted with it too.

## Security notes

- Not publicly accessible; reachable only from the security groups allowed by `database_security_group_id`.
- Encrypted at rest (storage, backups, snapshots, logs) and TLS required for every connection.
- The master password is generated and rotated by RDS in Secrets Manager; it is never in Terraform state or variables. Use IAM database authentication or per-app database users for applications.
- For production: `multi_az = true`, `deletion_protection = true`, `skip_final_snapshot = false`, a customer-managed key (`kms_key_arn`, fixed at creation), `backup_retention_period` of 14-35 days, Performance Insights on a supported class, and AWS Backup for cross-region copies.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `DBSubnetGroupDoesNotCoverEnoughAZs` | Subnets in only one AZ | Pass database subnets from at least two AZs |
| `InvalidParameterCombination: Cannot find version ...` / `DBParameterGroupFamily ... not found` | `engine_version` not available in the region | List versions: `aws rds describe-db-engine-versions --engine postgres --query 'DBEngineVersions[].EngineVersion'` |
| `InvalidParameterCombination: Performance Insights not supported for this configuration` | MySQL on db.t4g.micro/small | Use a larger class or keep `enable_performance_insights = false` |
| `MasterUsername ... cannot be used as it is a reserved word` | Reserved user name | Choose another `username` (the variable rejects the common ones) |
| `connection timed out` from the app | Security group or subnet routing | Allow the engine port from the app security group in `foundation/security-groups` |
| `no pg_hba.conf entry ... no encryption` / `Connections using insecure transport are prohibited` | Client connects without TLS | Use `sslmode=require` (psql) or `--ssl-mode=REQUIRED` (mysql) |
| `DBInstanceAlreadyExists` / final snapshot already exists | Old instance or snapshot with the same name | Delete it, or change `project` / `environment` |
