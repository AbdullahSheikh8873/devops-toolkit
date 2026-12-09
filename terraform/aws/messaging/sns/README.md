# AWS — SNS topic (`messaging/sns`)

An encrypted SNS topic with a least-privilege topic policy and subscriptions driven by variables: email addresses, SQS queues (fan-out) and Lambda functions, with optional filter policies.

## What this creates

- **SNS topic** `<project>-<env>-<name>` encrypted with `alias/aws/sns` (or a customer-managed key via `kms_key_id`).
- **Topic policy**: this account can manage and publish; `publisher_service_principals` (e.g. EventBridge, CloudWatch) may publish on behalf of this account only; publishing without TLS is denied.
- **Email subscriptions** from `email_subscriptions` (each recipient confirms by email).
- **SQS subscriptions** from `sqs_subscriptions` (raw delivery and filter policy per queue).
- **Lambda subscriptions** from `lambda_subscriptions`, with the `lambda:InvokeFunction` permission for this topic.

## Architecture

```mermaid
flowchart LR
  pub[Apps / IAM] -->|Publish, TLS| topic((SNS topic<br/>encrypted))
  svc[EventBridge / CloudWatch<br/>optional, CMK] -. publisher_service_principals .-> topic
  topic --> email[Email<br/>confirm link]
  topic -->|filter policy| sqs[(SQS queue)]
  topic -->|filter policy| fn[Lambda]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with SNS permissions (plus Lambda for Lambda subscriptions).
- No other folder is required for email subscriptions.
- SQS subscriptions: a queue from `terraform/aws/messaging/sqs` whose `sns_topic_arns` includes this topic's ARN (apply this folder, pass `topic_arn` there, apply both).
- Lambda subscriptions: a function from `terraform/aws/compute/lambda`.
- AWS-service publishers (EventBridge rules, CloudWatch alarms): a customer-managed key from `terraform/aws/security/kms` (Phase 4) whose key policy lets those services use `kms:GenerateDataKey*` and `kms:Decrypt`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `display_name` | Sender name shown in email notifications. Null = the topic name. | `string` | `null` | no |
| `email_subscriptions` | Email addresses to subscribe. Each recipient must click the confirmation link AWS sends. | `list(string)` | `[]` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `kms_key_id` | KMS key for encryption at rest: alias/aws/sns (AWS-managed, default), a customer-managed key ARN, or null (no encryption). AWS services such as EventBridge and CloudWatch alarms can only publish with a customer-managed key whose policy allows them. From security/kms: terraform output -raw key_arn | `string` | `"alias/aws/sns"` | no |
| `lambda_subscriptions` | Lambda functions to subscribe, by a short key. The invoke permission for SNS is created here. filter_policy is a JSON string on message attributes. | `map(object({ function_arn = string filter_policy = optional(string) }))` | `{}` | no |
| `name` | Topic role, used in its name: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"alerts"` | no |
| `publisher_service_principals` | AWS services allowed to publish to the topic from this account, e.g. ["events.amazonaws.com", "cloudwatch.amazonaws.com"]. Needs a customer-managed kms_key_id (or null). | `list(string)` | `[]` | no |
| `region` | AWS region to create the topic in. | `string` | `"us-east-1"` | no |
| `sqs_subscriptions` | SQS queues to subscribe, by a short key. The queue policy must allow this topic (messaging/sqs: sns_topic_arns). filter_policy is a JSON string on message attributes. | `map(object({ queue_arn = string raw_message_delivery = optional(bool, false) filter_policy = optional(string) }))` | `{}` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `email_subscription_arns` | Email subscription ARNs by address ("pending confirmation" until the recipient confirms). |
| `lambda_subscription_arns` | Lambda subscription ARNs by key. |
| `sqs_subscription_arns` | SQS subscription ARNs by key. |
| `topic_arn` | Topic ARN. Input sns_topic_arns for messaging/sqs, sns_target_arn for messaging/eventbridge, alarm actions for monitoring/cloudwatch. |
| `topic_name` | Topic name. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/messaging/sns
cp terraform.tfvars.example terraform.tfvars   # set project, owner, subscriptions
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Confirm the email subscriptions (click the link in the "AWS Notification - Subscription Confirmation" email), then publish:

```bash
aws sns publish --topic-arn "$(terraform output -raw topic_arn)" \
  --subject "Test" --message "Hello from Terraform" \
  --message-attributes '{"type":{"DataType":"String","StringValue":"order"}}'
```

Wire up the other folders:

```bash
terraform output -raw topic_arn                          # -> messaging/sqs sns_topic_arns, messaging/eventbridge sns_target_arn
cd ../sqs && terraform output -raw queue_arn             # -> sqs_subscriptions.<key>.queue_arn
cd ../../compute/lambda && terraform output -raw function_arn   # -> lambda_subscriptions.<key>.function_arn
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Publishes | on | $0.50 per million (first 1 million/month free) |
| Email deliveries | on | $2 per 100,000 (first 1,000/month free) |
| SQS and Lambda deliveries | on | $0 |
| `alias/aws/sns` encryption | on | $0 key; KMS requests $0.03 per 10,000 |
| Customer-managed key (`kms_key_id`) | off | $1 per key + KMS requests |
| **Total (defaults, light use)** | | **≈ $0** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Subscriptions and the Lambda permissions are removed with the topic. Unconfirmed email subscriptions expire after 3 days and are removed by AWS on their own.
- Remove the topic ARN from `messaging/sqs` (`sns_topic_arns`) and `messaging/eventbridge` afterwards.

## Security notes

- Encrypted at rest and TLS-only for publishing.
- Only this account can manage or publish to the topic; AWS services must be listed in `publisher_service_principals`, and only act on behalf of this account (`aws:SourceAccount`).
- Lambda subscribers get an invoke permission limited to this topic (`source_arn`).
- For production: a customer-managed key, delivery status logging for Lambda/SQS endpoints, and a dead-letter queue (`redrive_policy`) on important subscriptions.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Email subscription stays `PendingConfirmation` | Recipient has not clicked the link (check spam) | Confirm the email; Terraform shows it as pending until then |
| SQS queue receives nothing | Queue policy does not allow the topic, or a filter policy drops the message | Add `topic_arn` to `sns_topic_arns` in `messaging/sqs`; check `filter_policy` against the message attributes |
| EventBridge / CloudWatch alarms do not deliver | Topic uses `alias/aws/sns`, which AWS services cannot use | Use a customer-managed key that allows the service (the precondition blocks this mix) |
| `KMS.AccessDeniedException` on deliveries to SQS | The queue uses SSE-KMS and the key does not allow `sns.amazonaws.com` | Allow SNS in the queue key policy, or use SSE-SQS in `messaging/sqs` |
| `ResourceConflictException: The statement id ... provided already exists` | Another stack added the same Lambda permission | Remove the duplicate permission or rename the topic |
