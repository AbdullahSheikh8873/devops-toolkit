# AWS — CloudWatch logs, alarms and dashboard (`monitoring/cloudwatch`)

Variable-driven CloudWatch monitoring: log groups with retention and optional KMS, metric alarms for EC2 CPU, ALB 5xx and RDS free storage, a log metric filter with its alarm, a composite alarm, alarm actions to SNS and an overview dashboard built with `jsonencode`.

## What this creates

- **Log groups** `/<project>/<env>/<key>` from `log_groups` (one `app` group, 14 days, by default), optional customer-managed KMS key and Infrequent Access class.
- **Metric filters + alarms** from `metric_filters` (default: `app-errors` counts `ERROR` lines in the `app` group and alarms at 5 per 5 minutes). Filters can also target existing log groups, e.g. the CloudTrail group for CIS alerts.
- **EC2 CPU alarms** (`ec2_cpu_alarms`, ≥ 80 % for 15 minutes), **ALB 5xx alarms** (`alb_5xx_alarms`, target or ELB 5xx), **RDS free storage alarms** (`rds_free_storage_alarms`, < 2 GiB) — empty by default, one alarm per map entry.
- **Alarm actions**: every alarm notifies `alarm_topic_arns` (and on return to OK).
- **Composite alarm** `<project>-<env>-any-alarm`: ALARM when any alarm above is in ALARM.
- **Dashboard** `<project>-<env>-overview`: alarm status, EC2 CPU, ALB 5xx, RDS free storage, metric filter counts and a Logs Insights table of the latest errors (widgets appear only for what you configured).

## Architecture

```mermaid
flowchart LR
  apps[Apps / agents] -->|logs| lg[(Log groups<br/>/project/env/key)]
  lg --> mf[Metric filter<br/>ERROR count]
  mf --> a1[Alarm]
  ec2[EC2 CPU] --> a2[Alarm]
  alb[ALB 5xx] --> a3[Alarm]
  rds[RDS free storage] --> a4[Alarm]
  a1 & a2 & a3 & a4 --> comp{Composite alarm}
  a1 & a2 & a3 & a4 & comp --> sns[SNS topic<br/>messaging/sns]
  a1 & a2 & a3 & a4 --> dash[Dashboard]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with CloudWatch and CloudWatch Logs permissions.
- No folder is strictly required (the default creates a log group, a metric filter alarm and a dashboard).
- For notifications: an SNS topic from `terraform/aws/messaging/sns` with `publisher_service_principals = ["cloudwatch.amazonaws.com"]` and a customer-managed key (or no encryption) — CloudWatch cannot publish to topics encrypted with `alias/aws/sns`.
- Resources to monitor: `compute/ec2` (instance ID), `networking/alb` (ARN suffix), `database/rds` (identifier), `security/cloudtrail` (log group for CIS filters).
- Optional: a key from `terraform/aws/security/kms` with `logs.<region>.amazonaws.com` in `service_principals` for encrypted log groups.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `alarm_topic_arns` | SNS topics notified when an alarm fires. The topic must allow cloudwatch.amazonaws.com to publish (messaging/sns publisher_service_principals) and, if encrypted, use a customer-managed key. From messaging/sns: terraform output -raw topic_arn. Empty = alarms without actions. | `list(string)` | `[]` | no |
| `alb_5xx_alarms` | ALB 5xx alarms by key. load_balancer_arn_suffix from networking/alb: terraform output -raw alb_arn_suffix. metric_name: HTTPCode_Target_5XX_Count (app errors) or HTTPCode_ELB_5XX_Count (load balancer errors, e.g. no healthy targets). | `map(object({ load_balancer_arn_suffix = string metric_name = optional(string, "HTTPCode_Target_5XX_Count") threshold = optional(number, 10) period = optional(number, 300) evaluation_periods = optional(number, 1) }))` | `{}` | no |
| `ec2_cpu_alarms` | EC2 high-CPU alarms by key. From compute/ec2: terraform output -raw instance_id. | `map(object({ instance_id = string threshold = optional(number, 80) period = optional(number, 300) evaluation_periods = optional(number, 3) }))` | `{}` | no |
| `enable_composite_alarm` | Create a composite alarm that is in ALARM when any alarm of this folder is (one notification channel for paging). | `bool` | `true` | no |
| `enable_dashboard` | Create the &lt;project&gt;-&lt;env&gt;-overview dashboard (first 3 dashboards per account are free). | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `log_groups` | Log groups by key, named /&lt;project&gt;/&lt;env&gt;/&lt;key&gt;. kms_key_arn needs a key that allows logs.&lt;region&gt;.amazonaws.com (security/kms). log_group_class INFREQUENT_ACCESS halves ingestion cost but has no metric filters. | `map(object({ retention_in_days = optional(number, 14) kms_key_arn = optional(string) log_group_class = optional(string, "STANDARD") }))` | `{ app = {} }` | no |
| `metric_filters` | Metric filters with one alarm each, by key. Point at a log group of this folder (log_group_key) or any existing one (log_group_name, e.g. the CloudTrail log group). The metric counts matching lines (namespace &lt;project&gt;/&lt;env&gt; by default). | `map(object({ log_group_key = optional(string) log_group_name = optional(string) pattern = string metric_name = optional(string) namespace = optional(string) threshold = optional(number, 1) period = optional(number, 300) }))` | `{ app-errors = { log_group_key = "app" pattern = "?ERROR ?Error ?error" threshold = 5 } }` | no |
| `rds_free_storage_alarms` | RDS low free storage alarms by key. From database/rds: terraform output -raw db_instance_identifier. | `map(object({ db_instance_identifier = string threshold_gib = optional(number, 2) evaluation_periods = optional(number, 1) }))` | `{}` | no |
| `region` | AWS region of the monitored resources (alarms and dashboards are regional). | `string` | `"us-east-1"` | no |
| `send_ok_notifications` | Also notify the topics when an alarm returns to OK. | `bool` | `true` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `alarm_arns` | ARNs of every metric alarm created here. |
| `alarm_names` | Names of every metric alarm created here (useful for monitoring/user-notifications and CodeDeploy alarm rollback). |
| `composite_alarm_arn` | Composite alarm ARN (null when not created). |
| `dashboard_url` | Console URL of the dashboard (null when disabled). |
| `log_group_arns` | Log group ARNs by key. |
| `log_group_names` | Log group names by key. Pass to applications (e.g. compute/lambda, compute/ecs) or the CloudWatch agent. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/monitoring/cloudwatch
cp terraform.tfvars.example terraform.tfvars   # set project, owner, topics, alarms
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Collect the inputs from the other folders:

```bash
cd ../../messaging/sns       && terraform output -raw topic_arn                # -> alarm_topic_arns
cd ../../compute/ec2         && terraform output -raw instance_id              # -> ec2_cpu_alarms.<key>.instance_id
cd ../../networking/alb      && terraform output -raw alb_arn_suffix           # -> alb_5xx_alarms.<key>.load_balancer_arn_suffix
cd ../../database/rds        && terraform output -raw db_instance_identifier   # -> rds_free_storage_alarms.<key>.db_instance_identifier
cd ../../security/cloudtrail && terraform output -raw cloudwatch_log_group_name  # -> metric_filters.<key>.log_group_name
```

Test the metric filter alarm by writing error lines:

```bash
LG=$(terraform output -json log_group_names | jq -r .app)
aws logs create-log-stream --log-group-name "$LG" --log-stream-name test
for i in 1 2 3 4 5; do
  aws logs put-log-events --log-group-name "$LG" --log-stream-name test \
    --log-events timestamp=$(date +%s%3N),message="ERROR test $i"
done
terraform output -raw dashboard_url
```

Or force an alarm state: `aws cloudwatch set-alarm-state --alarm-name acme-dev-app-errors --state-value ALARM --state-reason test`.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Standard metric alarms | 1 (app-errors) | $0.10 each (first 10 free) |
| Composite alarm | on | $0.50 |
| Dashboard | on | $0 for the first 3 per account, then $3 |
| Log ingestion / storage | on | $0.50 per GB ingested, $0.03 per GB-month stored |
| Custom metric from the metric filter | on | $0.30 per metric (first 10 free) |
| Logs Insights queries (dashboard widget) | on | $0.005 per GB scanned when the dashboard is viewed |
| **Total (defaults, light logging)** | | **≈ $0.50–1** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Log groups are deleted together with their logs; export anything you need first (`aws logs create-export-task`).
- Alarms, the composite alarm and the dashboard have no data to clean up.

## Security notes

- Logs are encrypted at rest (AWS-owned key, or your CMK via `kms_key_arn`) and kept only as long as `retention_in_days`.
- Alarms only publish to the topics you list; the topic policy decides who receives them.
- Do not log secrets or personal data; use CloudWatch Logs data protection policies if applications might.
- For production: longer retention where audits require it, CMK-encrypted log groups, alarms on every critical dependency, and the CIS CloudTrail metric filters (root usage, unauthorized API calls, IAM / CloudTrail / KMS changes).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Alarm fires but no email arrives | Topic encrypted with `alias/aws/sns`, policy does not allow CloudWatch, or subscription not confirmed | Use a CMK and `publisher_service_principals` in `messaging/sns`; confirm the email subscription |
| Alarm stays `INSUFFICIENT_DATA` | Wrong dimension (instance ID, ARN suffix) or the resource emits no data yet | Check the input values; ALB/filter alarms treat missing data as OK |
| `ResourceAlreadyExistsException` for a log group | The application created it first | `terraform import 'aws_cloudwatch_log_group.this["app"]' /acme/dev/app` |
| `InvalidParameterException ... KMS key` on log group | Key policy does not allow CloudWatch Logs in this region | Add `logs.<region>.amazonaws.com` to `service_principals` in `security/kms` |
| `ValidationError` on the composite alarm | A child alarm was renamed or deleted outside Terraform | Re-apply; keep alarms managed here |
| Metric filter never matches | Pattern syntax (case-sensitive terms, JSON selectors) | Test with `aws logs test-metric-filter --filter-pattern ... --log-event-messages ...` |
