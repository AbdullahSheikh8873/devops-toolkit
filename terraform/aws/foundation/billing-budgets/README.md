# AWS — Billing budgets & cost alerts (`foundation/billing-budgets`)

> **Run this FIRST in any new AWS account.** It costs nothing and emails you before a forgotten NAT Gateway, EKS cluster or database turns into a surprise bill.

## What this creates

- **Monthly cost budget** `<project>-<env>-monthly-cost` for the whole account (`monthly_budget_limit`, $10 by default) with email alerts at **50%, 80% and 100% of actual** spend and **100% of forecasted** spend.
- **Optional per-service budgets** (`service_budgets`), e.g. EC2 compute, alerting at 80% actual and 100% forecasted.
- **Cost Anomaly Detection**: an AWS-services monitor (one per account) plus a daily email subscription for anomalies above `anomaly_threshold_usd`.
- **Optional cost allocation tags** (`activate_cost_allocation_tags`): activates `Project` and `Environment`, the tags every folder in this repo applies, so Cost Explorer can group by them.

## Architecture

```mermaid
flowchart LR
  bill[AWS billing data] --> b1[Monthly budget<br/>50/80/100% actual<br/>100% forecast]
  bill --> b2[Per-service budgets<br/>optional]
  bill --> mon[Anomaly monitor<br/>per AWS service]
  mon --> sub[Anomaly subscription<br/>daily, >= $5 impact]
  b1 & b2 & sub -->|email| you((alert_emails))
  tags[Project / Environment<br/>cost allocation tags] -.-> bill
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials of the **management/payer account** or an account with `budgets:*` and `ce:*` permissions.
- IAM users/roles need billing access: as root, enable *Account > IAM user and role access to Billing information* once.
- No other folder is required. In a new account apply this **before** `00-backend` (local state is fine; migrate later).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `alert_emails` | Email addresses that receive budget and cost anomaly alerts (max 10 per budget notification). | `list(string)` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `activate_cost_allocation_tags` | Activate user-defined cost allocation tags so costs can be grouped by them. Tags must already appear in billing data (up to 24h after first use). | `bool` | `false` | no |
| `actual_alert_thresholds` | Percentages of the budget at which an alert is sent based on ACTUAL spend. | `list(number)` | `[50, 80, 100]` | no |
| `anomaly_alert_frequency` | How often anomaly alerts are emailed: DAILY or WEEKLY (IMMEDIATE requires an SNS topic). | `string` | `"DAILY"` | no |
| `anomaly_threshold_usd` | Only alert on anomalies whose total cost impact is at least this many USD. | `number` | `5` | no |
| `cost_allocation_tag_keys` | Tag keys to activate as cost allocation tags. | `list(string)` | `["Project", "Environment"]` | no |
| `create_anomaly_monitor` | Create an AWS-services anomaly monitor. Accounts allow only ONE such monitor and many already have "Default-Services-Monitor": then set false and pass existing_anomaly_monitor_arn. | `bool` | `true` | no |
| `enable_anomaly_detection` | Subscribe alert_emails to Cost Anomaly Detection (free). | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `existing_anomaly_monitor_arn` | ARN of an existing anomaly monitor to subscribe to (used when create_anomaly_monitor = false). | `string` | `null` | no |
| `forecast_alert_thresholds` | Percentages of the budget at which an alert is sent based on FORECASTED spend. | `list(number)` | `[100]` | no |
| `monthly_budget_limit` | Monthly cost budget for the whole account, in USD. | `number` | `10` | no |
| `region` | AWS region for the provider. Budgets and Cost Explorer are global and served from us-east-1. | `string` | `"us-east-1"` | no |
| `service_budgets` | Optional per-service monthly budgets keyed by a short name. `service` is the Cost Explorer service name, e.g. "Amazon Elastic Compute Cloud - Compute". Alerts at 80% actual and 100% forecasted. | `map(object({ service = string limit = number }))` | `{}` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `active_cost_allocation_tags` | Cost allocation tag keys activated by this folder. |
| `anomaly_monitor_arn` | ARN of the anomaly monitor the email subscription uses (created or existing; null when disabled). |
| `anomaly_subscription_arn` | ARN of the cost anomaly email subscription (null when disabled). |
| `monthly_budget_limit_usd` | Monthly budget limit in USD. |
| `monthly_budget_name` | Name of the account-wide monthly cost budget. |
| `service_budget_names` | Names of the per-service budgets, keyed by the service_budgets key. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/foundation/billing-budgets
cp terraform.tfvars.example terraform.tfvars   # set project, owner, alert_emails, monthly_budget_limit
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Check whether the account already has a services anomaly monitor (many accounts get `Default-Services-Monitor` automatically):

```bash
aws ce get-anomaly-monitors --query 'AnomalyMonitors[].[MonitorName,MonitorArn,MonitorDimension]' --output table
```

If one exists, set `create_anomaly_monitor = false` and `existing_anomaly_monitor_arn = "<arn>"`.

Turn on cost allocation tags once resources with `Project`/`Environment` tags have existed for ~24 hours:

```bash
terraform apply -var activate_cost_allocation_tags=true
```

## Estimated monthly cost

| Item | Approx. USD / month |
|---|---|
| First 2 action-free budgets | $0 |
| Each additional budget (per-service budgets) | $0.02 per day ≈ $0.62 |
| Cost Anomaly Detection monitor + subscription | $0 |
| Cost allocation tags | $0 |
| **Total (defaults)** | **$0** |

Prices are estimates. Check the [AWS Pricing Calculator](https://calculator.aws/) and the [AWS Budgets pricing page](https://aws.amazon.com/aws-cost-management/aws-budgets/pricing/) for your usage.

## Destroy

```bash
terraform destroy
```

- Keep this folder applied for as long as the account is in use: destroy it last.
- Deactivating cost allocation tags only stops new grouping; historical data keeps the tags.

## Security notes

- Budget emails reveal spend information: use a team distribution list, not personal addresses, in real organizations.
- Budgets only **alert**; they do not stop resources. Destroy practice stacks with `terraform destroy` as soon as you are done.
- For automatic actions (e.g. apply an IAM deny policy at 100%) see *AWS Budgets actions*; not enabled here to avoid surprises.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `ValidationException: Limit exceeded on dimensional spend monitor creation` | The account already has an AWS-services monitor | `create_anomaly_monitor = false` + `existing_anomaly_monitor_arn` |
| `AccessDeniedException` on budgets / ce | IAM access to billing is disabled, or a member account in an Organization | Enable IAM billing access as root, or apply from the management account |
| `Tag keys not found` when activating cost allocation tags | The tags are not in billing data yet | Wait ~24h after tagged resources exist, then enable `activate_cost_allocation_tags` |
| No alert emails arrive | Spend has not crossed a threshold, or mail is filtered | Lower `monthly_budget_limit` temporarily to test; check spam |
| `DuplicateRecordException` | A budget with the same name already exists | Change `project`/`environment` or import: `terraform import aws_budgets_budget.monthly <account_id>:<name>` |
