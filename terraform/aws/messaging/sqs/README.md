# AWS — SQS queue + DLQ (`messaging/sqs`)

An encrypted SQS queue with a dead-letter queue and redrive policy, long polling, a TLS-only queue policy, and optional permissions for SNS topics and EventBridge rules to deliver messages. A FIFO variant is one variable away.

## What this creates

- **Main queue** `<project>-<env>-<name>` (standard by default, `.fifo` with `fifo_queue = true`): 30 s visibility timeout, 4-day retention, 20 s long polling.
- **Dead-letter queue** `<project>-<env>-<name>-dlq` (14-day retention). A **redrive policy** moves messages there after 5 failed receives; a **redrive allow policy** lets only the main queue use it.
- **Encryption at rest**: SSE-SQS (free) by default, SSE-KMS with `kms_key_arn`.
- **Queue policies** on both queues: deny any request without TLS. The main queue also lets `sns_topic_arns` and `eventbridge_rule_arns` send messages (scoped with `aws:SourceArn`).

## Architecture

```mermaid
flowchart LR
  producer[Producer app] -->|SendMessage, TLS| q[(Main queue<br/>SSE-SQS)]
  sns[SNS topic<br/>optional] -. sns_topic_arns .-> q
  eb[EventBridge rule<br/>optional] -. eventbridge_rule_arns .-> q
  q -->|ReceiveMessage, long poll| consumer[Consumer / Lambda]
  q -->|after 5 failed receives| dlq[(Dead-letter queue<br/>14 days)]
  dlq -. redrive after the fix .-> q
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with SQS permissions (plus KMS for SSE-KMS).
- No other folder is required. To fan out from SNS or route from EventBridge, apply those folders and pass their ARNs back here (`sns_topic_arns`, `eventbridge_rule_arns`), then apply again.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `content_based_deduplication` | FIFO only: deduplicate by a SHA-256 of the body, so senders need no MessageDeduplicationId. | `bool` | `false` | no |
| `delay_seconds` | Delay before a new message becomes visible. | `number` | `0` | no |
| `dlq_message_retention_seconds` | How long the dead-letter queue keeps a message (default and maximum 14 days). Keep it longer than message_retention_seconds: the original enqueue time is kept on standard queues. | `number` | `1209600` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `eventbridge_rule_arns` | EventBridge rules allowed to send to the main queue. From messaging/eventbridge: terraform output -raw rule_arn | `list(string)` | `[]` | no |
| `fifo_queue` | FIFO queue (exactly-once processing, strict order per message group) instead of a standard queue. Changing it replaces both queues. | `bool` | `false` | no |
| `kms_data_key_reuse_period_seconds` | SSE-KMS only: how long SQS reuses a data key before calling KMS again (longer = fewer KMS requests). | `number` | `300` | no |
| `kms_key_arn` | Customer-managed KMS key (SSE-KMS). Null = SSE-SQS (SQS-managed keys, free). Senders like SNS / EventBridge then need kms:GenerateDataKey and kms:Decrypt in the key policy. From security/kms: terraform output -raw key_arn | `string` | `null` | no |
| `max_receive_count` | Receives before a message moves to the dead-letter queue. | `number` | `5` | no |
| `message_retention_seconds` | How long the main queue keeps a message (default 4 days). | `number` | `345600` | no |
| `name` | Queue role, used in its name: &lt;project&gt;-&lt;env&gt;-&lt;name&gt; (+ -dlq, + .fifo). | `string` | `"jobs"` | no |
| `receive_wait_time_seconds` | Long polling: how long ReceiveMessage waits for a message. 20 cuts empty receives (and cost). | `number` | `20` | no |
| `region` | AWS region to create the queues in. | `string` | `"us-east-1"` | no |
| `sns_topic_arns` | SNS topics allowed to send to the main queue (for SNS -&gt; SQS fan-out). From messaging/sns: terraform output -raw topic_arn | `list(string)` | `[]` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `visibility_timeout_seconds` | How long a received message stays hidden from other consumers. Set it to at least 6x the consumer's processing time (6x the Lambda timeout for Lambda consumers). | `number` | `30` | no |

## Outputs

| Name | Description |
|------|-------------|
| `dlq_arn` | Dead-letter queue ARN. |
| `dlq_name` | Dead-letter queue name: alarm on its ApproximateNumberOfMessagesVisible. |
| `dlq_url` | Dead-letter queue URL. |
| `queue_arn` | Main queue ARN. Input sqs_subscriptions for messaging/sns, sqs_target_arn for messaging/eventbridge, dead_letter_target_arn for compute/lambda. |
| `queue_name` | Main queue name (CloudWatch QueueName dimension). |
| `queue_url` | Main queue URL, for SendMessage / ReceiveMessage. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/messaging/sqs
cp terraform.tfvars.example terraform.tfvars   # set project and owner
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Send, receive and delete a message:

```bash
URL=$(terraform output -raw queue_url)
aws sqs send-message --queue-url "$URL" --message-body '{"job":"resize","id":42}'
aws sqs receive-message --queue-url "$URL" --wait-time-seconds 20 --max-number-of-messages 1
aws sqs delete-message --queue-url "$URL" --receipt-handle "<ReceiptHandle from the receive>"
```

Allow other folders to deliver here:

```bash
cd ../sns         && terraform output -raw topic_arn   # -> sns_topic_arns
cd ../eventbridge && terraform output -raw rule_arn    # -> eventbridge_rule_arns
```

Redrive messages from the DLQ back to the main queue once the consumer is fixed:

```bash
aws sqs start-message-move-task --source-arn "$(terraform output -raw dlq_arn)"
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Standard queue requests | on | $0.40 per million (first 1 million/month free) |
| FIFO queue requests (`fifo_queue = true`) | off | $0.50 per million |
| SSE-SQS encryption | on | $0 |
| SSE-KMS (`kms_key_arn`) | off | $1 per key + $0.03 per 10,000 KMS requests (reduced by `kms_data_key_reuse_period_seconds`) |
| **Total (defaults, light use)** | | **≈ $0** |

Every 64 KB chunk of a message counts as one request; long polling (20 s) avoids paying for empty receives.

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Messages still in either queue are deleted with it. A queue name cannot be reused for 60 seconds after deletion.
- Remove this queue from SNS subscriptions / EventBridge targets first (destroy or re-apply those folders), or they keep failing deliveries.

## Security notes

- Encrypted at rest (SSE-SQS) and TLS-only through the queue policy.
- No cross-account or public access; SNS and EventBridge can send only from the exact topic / rule ARNs you list.
- Consumers need `sqs:ReceiveMessage`, `sqs:DeleteMessage`, `sqs:GetQueueAttributes` on `queue_arn`; producers only `sqs:SendMessage`.
- For production: SSE-KMS with a customer-managed key when you need key-level access control, a CloudWatch alarm on the DLQ's `ApproximateNumberOfMessagesVisible > 0` (`monitoring/cloudwatch`), and a visibility timeout of at least 6x the consumer's processing time.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Messages processed twice | Visibility timeout shorter than processing time | Raise `visibility_timeout_seconds` (>= 6x the Lambda timeout), or use `fifo_queue = true` |
| SNS / EventBridge delivers nothing | ARN missing from `sns_topic_arns` / `eventbridge_rule_arns` | Add the ARN and apply again |
| Deliveries fail with a KMS error | SSE-KMS key policy does not allow `sns.amazonaws.com` / `events.amazonaws.com` | Grant those services `kms:GenerateDataKey` and `kms:Decrypt` on the key, or keep SSE-SQS |
| `InvalidParameterValue: The queue name ... FIFO queue name must end with the .fifo suffix` | Switching `fifo_queue` on an existing queue | Changing FIFO replaces both queues: drain them first |
| `QueueDeletedRecently` | Re-created within 60 s of deletion | Wait a minute and apply again |
| `MissingParameter: The request must contain the parameter MessageGroupId` | Sending to a FIFO queue without a group | Pass `--message-group-id` (and a deduplication ID unless `content_based_deduplication`) |
