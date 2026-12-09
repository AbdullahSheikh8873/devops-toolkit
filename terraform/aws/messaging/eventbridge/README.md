# AWS — EventBridge bus, rule and scheduler (`messaging/eventbridge`)

A custom EventBridge event bus with a rule that routes matching events to Lambda, SQS and/or SNS targets (with retries and a dead-letter queue), an EventBridge Scheduler example that invokes a target on a schedule, and an optional event archive for replay.

## What this creates

- **Custom event bus** `<project>-<env>-<name>` (AWS-owned key, or `kms_key_arn`).
- **Rule** `<project>-<env>-<name>-rule` with an event pattern (example: `source = <project>.orders`, `detail-type = OrderPlaced`; `event_pattern` replaces it).
- **Targets** for each ARN that is set: `lambda_target_arn` (with its invoke permission), `sqs_target_arn`, `sns_target_arn`. Each has a retry policy (1 hour / 10 retries) and a dead-letter queue.
- **Dead-letter queue** `<project>-<env>-<name>-dlq` (SSE-SQS, TLS-only, writable only by this rule and the schedule role).
- **EventBridge Scheduler** example (`enable_schedule`): schedule group, schedule `rate(1 hour)` in UTC invoking one target with a JSON payload, its IAM role (least privilege on that target and the DLQ), retries and DLQ.
- Optional **event archive** on the bus (`enable_archive`, 7-day retention) to replay events.

## Architecture

```mermaid
flowchart LR
  prod[Producers<br/>PutEvents] --> bus{{Custom event bus}}
  bus --> rule[Rule<br/>event pattern]
  rule --> fn[Lambda]
  rule --> sqs[(SQS queue)]
  rule --> sns((SNS topic))
  rule -. failed after retries .-> dlq[(DLQ)]
  sched[Scheduler<br/>rate 1 hour] -->|IAM role| sqs
  sched -. failed .-> dlq
  bus -. enable_archive .-> archive[(Archive<br/>replay)]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with EventBridge, Scheduler, SQS, IAM and Lambda permissions.
- At least one target from another folder:
  - `terraform/aws/compute/lambda` (`function_arn`): nothing else to do, the permission is created here.
  - `terraform/aws/messaging/sqs` (`queue_arn`): add this folder's `rule_arn` to `eventbridge_rule_arns` there and apply it again.
  - `terraform/aws/messaging/sns` (`topic_arn`): the topic needs `publisher_service_principals = ["events.amazonaws.com"]` and a customer-managed key.
- Without any target only the bus, rule, DLQ and archive are created (no schedule).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `archive_retention_days` | Days to keep archived events. 0 = forever. | `number` | `7` | no |
| `enable_archive` | Archive events from the bus so they can be replayed later. | `bool` | `false` | no |
| `enable_dlq` | Create an SQS dead-letter queue for events (and scheduled invocations) that cannot be delivered after all retries. | `bool` | `true` | no |
| `enable_schedule` | Create the EventBridge Scheduler example. It needs at least one target ARN. | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `event_pattern` | JSON event pattern of the rule. Null = the example: source "&lt;project&gt;.orders" and detail-type "OrderPlaced". | `string` | `null` | no |
| `kms_key_arn` | Customer-managed KMS key for events on the bus, the archive and the schedule. Null = AWS-owned keys. The key policy must allow events.amazonaws.com (and scheduler.amazonaws.com). From security/kms: terraform output -raw key_arn | `string` | `null` | no |
| `lambda_target_arn` | Lambda function invoked by the rule (the invoke permission is created here). From compute/lambda: terraform output -raw function_arn | `string` | `null` | no |
| `maximum_event_age_in_seconds` | Stop retrying an event after this many seconds. | `number` | `3600` | no |
| `maximum_retry_attempts` | Retries per event before it goes to the dead-letter queue. | `number` | `10` | no |
| `name` | Bus role, used in resource names: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"events"` | no |
| `region` | AWS region to create the event bus in. | `string` | `"us-east-1"` | no |
| `schedule` | Schedule: rate(...), cron(...) or at(...) expression, IANA timezone, target (lambda, sqs or sns; null = the first one set, in that order) and JSON input (null = a sample payload). | `object({ expression = optional(string, "rate(1 hour)") timezone = optional(string, "UTC") target = optional(string) input = optional(string) })` | `{}` | no |
| `sns_target_arn` | SNS topic receiving matched events. The topic must allow events.amazonaws.com and use a customer-managed key (messaging/sns: publisher_service_principals). From messaging/sns: terraform output -raw topic_arn | `string` | `null` | no |
| `sqs_target_arn` | SQS queue receiving matched events. Its queue policy must allow the rule (messaging/sqs: eventbridge_rule_arns). From messaging/sqs: terraform output -raw queue_arn | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `archive_arn` | Event archive ARN (null when enable_archive = false). |
| `dlq_arn` | Dead-letter queue ARN (null when enable_dlq = false). |
| `dlq_url` | Dead-letter queue URL (null when enable_dlq = false). |
| `event_bus_arn` | Custom event bus ARN, for producer IAM policies (events:PutEvents). |
| `event_bus_name` | Custom event bus name (PutEvents --event-bus-name). |
| `rule_arn` | Rule ARN. Input eventbridge_rule_arns for messaging/sqs. |
| `rule_name` | Rule name. |
| `schedule_arn` | EventBridge Scheduler schedule ARN (null when no schedule was created). |
| `scheduler_role_arn` | IAM role used by the schedule (null when no schedule was created). |
| `target_ids` | Target IDs attached to the rule. |
| `test_event_command` | AWS CLI command that puts an event matching the example pattern. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/messaging/eventbridge
cp terraform.tfvars.example terraform.tfvars   # set project, owner and at least one target ARN
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the targets from other folders and allow the rule on the queue:

```bash
cd ../sqs && terraform output -raw queue_arn                    # -> sqs_target_arn
cd ../eventbridge && terraform output -raw rule_arn             # -> messaging/sqs eventbridge_rule_arns, then apply sqs
cd ../../compute/lambda && terraform output -raw function_arn   # -> lambda_target_arn
```

Send a test event and check the queue:

```bash
eval "$(terraform output -raw test_event_command)"
aws sqs receive-message --queue-url "$(cd ../sqs && terraform output -raw queue_url)" --wait-time-seconds 20
aws sqs get-queue-attributes --queue-url "$(terraform output -raw dlq_url)" --attribute-names ApproximateNumberOfMessages
```

Replay archived events (`enable_archive = true`):

```bash
aws events start-replay --replay-name replay-1 --event-source-arn "$(terraform output -raw event_bus_arn)" \
  --event-start-time 2026-12-10T00:00:00Z --event-end-time 2026-12-10T12:00:00Z \
  --destination "{\"Arn\":\"$(terraform output -raw event_bus_arn)\"}"
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Custom events published | on | $1.00 per million |
| Rule matching and delivery to targets | on | $0 |
| EventBridge Scheduler | on | first 14 million invocations/month free, then $1.00 per million (hourly = 720/month) |
| DLQ (SQS) | on | $0 for light use |
| Archive (`enable_archive`) | off | $0.10 per GB archived + $0.023 per GB-month stored |
| Replay | off | $0.10 per GB replayed |
| **Total (defaults, light use)** | | **≈ $0-1** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Remove `rule_arn` from `eventbridge_rule_arns` in `messaging/sqs` afterwards.
- Events still in the DLQ are deleted with it; inspect them first if they matter.
- Replays in progress must finish or be cancelled (`aws events cancel-replay`) before the archive can be deleted.

## Security notes

- Producers need `events:PutEvents` on `event_bus_arn` only; the bus accepts events from this account only (no bus policy).
- The Lambda permission, the DLQ policy and the expected SQS queue policy are all scoped to this rule's ARN (`aws:SourceArn`); the scheduler role trusts Scheduler in this account only and can invoke just its one target.
- The DLQ is encrypted (SSE-SQS) and TLS-only. Undeliverable events contain your event data: alarm on it and drain it.
- For production: a customer-managed key (`kms_key_arn`) whose policy allows `events.amazonaws.com` and `scheduler.amazonaws.com`, `enable_archive = true` for replay, a CloudWatch alarm on the DLQ depth and on the rule's `FailedInvocations` metric.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Events published but no target invoked | Pattern does not match (source / detail-type), or the event went to the default bus | Check `event_pattern`; pass `--event-bus-name`; `aws events test-event-pattern` |
| `FailedInvocations` on the SQS target, events in the DLQ | Queue policy does not allow the rule | Add `rule_arn` to `eventbridge_rule_arns` in `messaging/sqs` and apply it |
| SNS target fails with a KMS error | Topic encrypted with `alias/aws/sns` | Use a customer-managed key on the topic that allows `events.amazonaws.com` |
| `schedule.target names a target whose ARN is not set` | `schedule.target` points at an unset target | Set that target ARN or change `schedule.target` |
| `ValidationException: The execution role you provide must allow AWS EventBridge Scheduler to assume the role` | IAM role not yet propagated | Apply again after a few seconds |
| `ValidationException: Invalid Schedule Expression` | Wrong rate / cron syntax | Use `rate(5 minutes)` or a 6-field `cron(0 9 ? * MON-FRI *)` |
