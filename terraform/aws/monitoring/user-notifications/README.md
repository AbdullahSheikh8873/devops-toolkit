# AWS — User Notifications (`monitoring/user-notifications`)

AWS User Notifications delivers AWS events (CloudWatch alarm state changes, EC2 state changes, AWS Health, ...) to people through one central service, without building an SNS topic per alert. This folder sets up the notification hub, a notification configuration, event rules and email contacts.

## What this creates

- **Notification hubs** in `hub_regions` (`us-east-1` by default) — account-wide storage for notification data. Optional with `create_notification_hubs`.
- **Notification configuration** `<project>-<env>-<name>` with `SHORT` aggregation (similar events within 5 minutes are grouped into one notification).
- **Event rules** from `event_rules` — by default every **CloudWatch alarm entering ALARM** in the hub regions.
- **Email contacts** from `email_contacts` (`aws_notificationscontacts_email_contact`) associated with the configuration as delivery channels.

## Architecture

```mermaid
flowchart LR
  cw[CloudWatch alarm<br/>state change] --> eb((EventBridge<br/>default bus))
  ec2[EC2 / Health / ...] --> eb
  eb -->|event rules| cfg[Notification configuration<br/>aggregation SHORT]
  hub[(Notification hub<br/>us-east-1)] --- cfg
  cfg -->|after verification| mail[Email contacts]
  cfg --> console[Console notification center<br/>+ mobile app]
```

## Prerequisites

- Terraform >= 1.10 (AWS provider ~> 6.0 includes the `aws_notifications_*` resources), AWS CLI v2, credentials with `notifications:*` and `notifications-contacts:*` permissions.
- No other folder is required. Alarms to notify about come from `terraform/aws/monitoring/cloudwatch` (or anywhere else in the watched regions).
- **Notification hubs are account-wide.** If the account already has hubs (created in the console or by another stack), set `create_notification_hubs = false`, otherwise the apply fails with a conflict.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `email_contacts` | Email contacts by short key, e.g. { oncall = "oncall@example.com" }. Each address receives a verification email and gets notifications only after clicking it. | `map(string)` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `aggregation_duration` | Group similar events before notifying: NONE (send each), SHORT (5 minutes) or LONG (12 hours). | `string` | `"SHORT"` | no |
| `create_notification_hubs` | Create the notification hubs. Hubs are account-wide: set false if the account already has them (another stack or the console) and import or leave them alone. | `bool` | `true` | no |
| `description` | Notification configuration description. Null = a generated one. | `string` | `null` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `event_rules` | Events that trigger a notification, by key. source and event_type are the EventBridge source and detail-type; event_pattern is a JSON EventBridge pattern for the rest of the event. regions default to hub_regions. | `map(object({ source = string event_type = string event_pattern = optional(string) regions = optional(list(string)) }))` | `{ cloudwatch-alarms = { source = "aws.cloudwatch" event_type = "CloudWatch Alarm State Change" event_pattern = "{\"detail\":{\"state\":{\"value\":[\"ALARM\"]}}}" } }` | no |
| `hub_regions` | Regions where notification data is stored and replicated (1-3). Event rules watch these regions unless they list their own. | `list(string)` | `["us-east-1"]` | no |
| `name` | Notification configuration role, used in its name: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"alarms"` | no |
| `region` | Region the provider calls. The User Notifications and contacts APIs are served from us-east-1; keep the default unless AWS documents otherwise. | `string` | `"us-east-1"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `console_url` | AWS User Notifications console (check delivery status and contact activation here). |
| `email_contact_arns` | Email contact ARNs by key. Contacts must be activated through the verification email. |
| `event_rule_arns` | Event rule ARNs by key. |
| `notification_configuration_arn` | Notification configuration ARN. |
| `notification_hub_regions` | Regions with a notification hub created by this folder. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/monitoring/user-notifications
cp terraform.tfvars.example terraform.tfvars   # set project, owner, email_contacts
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

**Email confirmation step (required):** every address in `email_contacts` receives an email from AWS Notifications ("Verify your email address"). Notifications are delivered only after the recipient clicks the verification link. Check the contact status in the console (`terraform output -raw console_url` → *Delivery channels*); a contact can be re-sent its code from there. Check spam folders if nothing arrives.

Test with an alarm from `monitoring/cloudwatch`:

```bash
aws cloudwatch set-alarm-state --alarm-name acme-dev-app-errors --state-value ALARM --state-reason "User Notifications test"
```

With `SHORT` aggregation the email arrives within about five minutes; the notification also appears in the console notification center.

Useful inputs from other folders:

```bash
cd ../cloudwatch && terraform output -json alarm_names   # names to filter on with an alarmName prefix pattern
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| User Notifications (hubs, configurations, email delivery) | on | $0 — AWS User Notifications has no charge |
| Underlying events (CloudWatch alarms, EventBridge default bus for AWS events) | on | $0 for AWS service events; alarms are billed in `monitoring/cloudwatch` |
| **Total (defaults)** | | **$0** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Contacts, rules, the configuration and the hubs created here are deleted. Deleting the last hub removes stored notification history for the account.
- If other notification configurations in the account still need the hubs, keep them: `terraform state rm 'aws_notifications_notification_hub.this'` before `terraform destroy`.

## Security notes

- Contacts must prove ownership of the address before anything is delivered.
- Notifications contain event details (alarm names, resource IDs, account ID); send them only to people who may see that information.
- Event rules watch only the regions you list.
- For production: narrow `event_pattern` to the alarms that matter (e.g. `alarmName` prefix), use `LONG` aggregation for noisy sources, and add chat channels (Amazon Q Developer in chat applications) in the console for on-call teams.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `ConflictException` creating a notification hub | The account already has a hub in that region | `create_notification_hubs = false`, or `terraform import 'aws_notifications_notification_hub.this["us-east-1"]' us-east-1` |
| Apply succeeds but no email arrives | Contact not verified yet, or aggregation delay | Click the verification link; wait for the aggregation window |
| `ValidationException` on an event rule | Invalid source/event_type pair or pattern JSON | Use the exact EventBridge `source` and `detail-type`; the pattern must not repeat them |
| Region error / endpoint not found | Provider region is not one served by the User Notifications API | Keep `region = "us-east-1"` |
| `AccessDeniedException` | Missing `notifications:*` / `notifications-contacts:*` permissions | Grant them to the deploying role |
