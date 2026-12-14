# Azure — Log Analytics & Monitor (`monitoring/log-analytics-monitor`)

The central monitoring folder: a Log Analytics workspace that the other folders send logs to, workspace-based Application Insights, an email action group, metric alerts for VMs and App Service, subscription activity log alerts and a diagnostic setting example.

## What this creates

- **Log Analytics workspace** `log-<project>-<env>` (PerGB2018): `retention_in_days` (default 30), optional daily cap (`daily_quota_gb`), shared-key ingestion toggle.
- **Application Insights** `appi-<project>-<env>` (`create_application_insights`), **workspace-based**: its telemetry is stored in the workspace above (classic Application Insights is retired).
- **Action group** `ag-<project>-<env>` with one email receiver per `alert_email_addresses` entry (common alert schema).
- **Metric alerts**, one per resource:
  - **VM CPU**: `Percentage CPU` average > `vm_cpu_threshold_percent` (80) for every ID in `vm_ids` (severity 2)
  - **App Service 5xx**: `Http5xx` total > `app_service_5xx_threshold` (10) for every ID in `app_service_ids` (severity 1)
- **Activity log alerts** (`enable_activity_log_alerts`, subscription scope, free):
  - a **role assignment** was created or changed (`Microsoft.Authorization/roleAssignments/write`)
  - **service health**: incidents, maintenance and security advisories for this region
- **Diagnostic setting example** for `diagnostic_target_resource_id`: `enabled_log` category groups (`allLogs` / `audit`) and `enabled_metric` (`AllMetrics`) to the workspace. These are the azurerm 5.x blocks (`log`, `metric` and `retention_policy` were removed in 5.0; retention is set on the workspace).

## Architecture

```mermaid
flowchart LR
  vm[VMs<br/>compute/virtual-machine] -->|Percentage CPU| ma1{{alert: CPU > 80%}}
  app[App Service<br/>compute/app-service] -->|Http5xx| ma2{{alert: 5xx > 10}}
  app -->|telemetry| appi[appi-acme-dev]
  appi --> law[(log-acme-dev<br/>30 days)]
  res[Any resource<br/>diagnostic_target_resource_id] -. diagnostic setting .-> law
  others[aks, container-apps,<br/>key-vault, storage-account] -. log_analytics_workspace_id .-> law
  sub[Subscription activity log] --> al{{alerts: role assignment,<br/>service health}}
  ma1 --> ag[ag-acme-dev]
  ma2 --> ag
  al --> ag
  ag -->|email| oncall([on-call])
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Contributor** on the resource group (or **Log Analytics Contributor** + **Monitoring Contributor**), and **Reader** on the subscription for the activity log alerts. The diagnostic setting also needs write access to the target resource.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.OperationalInsights`** and **`Microsoft.Insights`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.OperationalInsights
  az provider register --namespace Microsoft.Insights
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`). Apply this folder **before** the folders that take `log_analytics_workspace_id`, and **after** the VMs / apps you list in `vm_ids` / `app_service_ids` (or re-apply when you add them).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `alert_email_addresses` | Email addresses that receive every alert of this folder (action group email receivers). Empty = alerts fire with no notification. | `list(string)` | `[]` | no |
| `alert_window_size` | Metric alert evaluation window (ISO 8601): PT1M, PT5M, PT15M, PT30M, PT1H. | `string` | `"PT5M"` | no |
| `app_service_5xx_threshold` | HTTP 5xx alert threshold (total responses over alert_window_size). | `number` | `10` | no |
| `app_service_ids` | Resource IDs of App Service / Function apps that get an HTTP 5xx alert (for example the web_app_id output of compute/app-service). App names must be unique in the list. | `list(string)` | `[]` | no |
| `application_insights_local_authentication_enabled` | Accept telemetry sent with only the connection string (instrumentation key). Set false to require Entra ID auth (Monitoring Metrics Publisher role) in the SDK. | `bool` | `true` | no |
| `application_insights_type` | Application Insights application type: web, java, Node.JS, other, ios, MobileCenter, phone, store. | `string` | `"web"` | no |
| `create_application_insights` | Create a workspace-based Application Insights component. | `bool` | `true` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `daily_quota_gb` | Daily ingestion cap in GB; ingestion stops for the rest of the day when reached. -1 = no cap. | `number` | `-1` | no |
| `diagnostic_log_category_groups` | Log category groups for the diagnostic setting: allLogs or audit. Empty for resources without logs. | `list(string)` | `["allLogs"]` | no |
| `diagnostic_metric_categories` | Metric categories for the diagnostic setting, usually ["AllMetrics"]. Empty for resources without platform metrics. | `list(string)` | `["AllMetrics"]` | no |
| `diagnostic_target_resource_id` | Resource ID whose logs and metrics are sent to the workspace (for example a Key Vault, SQL database or App Service). null = no diagnostic setting. | `string` | `null` | no |
| `enable_activity_log_alerts` | Create the subscription-level activity log alerts (role assignment written, service health). Free. | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `location` | Azure region of the workspace, Application Insights and alerts. | `string` | `"eastus"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-monitor". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.OperationalInsights", "Microsoft.Insights"]` | no |
| `retention_in_days` | Days to keep data in the workspace (30-730). The first 31 days are free on PerGB2018; longer retention is billed per GB per month. | `number` | `30` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `vm_cpu_threshold_percent` | VM CPU alert threshold (average percent over alert_window_size). | `number` | `80` | no |
| `vm_ids` | Resource IDs of virtual machines that get a CPU alert (for example the vm_id output of compute/virtual-machine). VM names must be unique in the list. | `list(string)` | `[]` | no |
| `workspace_local_authentication_enabled` | Allow shared-key ingestion into the workspace. Container Apps environments (compute/container-apps) and legacy agents need it; set false when only Azure Monitor Agent / diagnostic settings write here. | `bool` | `true` | no |

## Outputs

| Name | Description |
|------|-------------|
| `action_group_id` | Resource ID of the email action group, for alerts created in other folders. |
| `application_insights_connection_string` | Application Insights connection string (APPLICATIONINSIGHTS_CONNECTION_STRING app setting). Sensitive: read with terraform output -raw. |
| `application_insights_id` | Resource ID of Application Insights, or null. |
| `log_analytics_workspace_customer_id` | Workspace (customer) ID used by agents and KQL queries (az monitor log-analytics query --workspace). |
| `log_analytics_workspace_id` | Resource ID of the Log Analytics workspace (log_analytics_workspace_id input of the other folders). |
| `log_analytics_workspace_name` | Name of the workspace. |
| `metric_alert_ids` | Metric alert IDs keyed by &lt;vm\|app&gt;:&lt;resource name&gt;. |
| `resource_group_name` | Resource group of the workspace and alerts. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/monitoring/log-analytics-monitor
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, alert_email_addresses
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan

terraform output -raw log_analytics_workspace_id   # for aks, container-apps, key-vault, storage-account ...
terraform output -raw application_insights_connection_string   # APPLICATIONINSIGHTS_CONNECTION_STRING
```

Add alerts for resources from other folders:

```hcl
vm_ids          = ["<compute/virtual-machine: terraform output -raw vm_id>"]
app_service_ids = ["<compute/app-service: terraform output -raw web_app_id>"]
```

Query the workspace:

```bash
az monitor log-analytics query \
  --workspace "$(terraform output -raw log_analytics_workspace_customer_id)" \
  --analytics-query "AzureActivity | summarize count() by OperationNameValue | top 10 by count_" -o table
```

Each email receiver gets a confirmation email from Azure Monitor when the action group is created.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Log ingestion (Analytics logs, PerGB2018) | on | ~$2.30 per GB (first 5 GB / month free per billing account) |
| Retention beyond 31 days | off (30 days) | ~$0.10 per GB per month |
| Application Insights | on | billed as workspace ingestion above |
| Metric alert rule | per VM / app | ~$0.10 per rule (one time series) |
| Activity log alerts | on | free |
| Email notifications | on | first 1,000 free, then $2 per 100 k |
| **Total (defaults, light practice use)** | | **~$0 – $5** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroy the folders that send logs here first, or remove their `log_analytics_workspace_id`. Their diagnostic settings otherwise point at a deleted workspace.
- The workspace is **soft-deleted for 14 days**; creating one with the same name in the same resource group recovers it. To delete it for good: `az monitor log-analytics workspace delete --force true -g <rg> -n <name>`.

## Security notes

- Secure by default: workspace-based Application Insights (one access-controlled store), role assignment alerts to catch privilege changes, service health alerts, no secrets in outputs (the connection string is `sensitive`).
- Shared-key ingestion is on by default (`workspace_local_authentication_enabled`) because Container Apps environments and legacy agents need it. Set it to false when only Azure Monitor Agent and diagnostic settings write here.
- Set `application_insights_local_authentication_enabled = false` to require Entra ID (role **Monitoring Metrics Publisher**) for telemetry, so a leaked connection string cannot inject data.
- Give readers **Log Analytics Reader** on the workspace (or use resource-context access) instead of Contributor; logs can contain sensitive data.
- checkov has no checks for these resource types (0 resources scanned).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `MissingSubscriptionRegistration ... Microsoft.Insights` | Provider not registered | `az provider register --namespace Microsoft.Insights` |
| `The metric namespace ... does not exist` / `Couldn't find a metric named Http5xx` | ID in `vm_ids` / `app_service_ids` is the wrong type, or the resource has no data yet | Use the exact resource ID; wait until the resource has emitted metrics |
| `Category 'allLogs' is not supported` | Target resource has no log categories / category groups | `diagnostic_log_category_groups = []` (or `["audit"]`) |
| `Diagnostic setting ... already exists with the same destination` | The target already sends the same categories to this workspace | Remove the other setting or pick another target |
| `Workspace name ... is in a deleted state` | A soft-deleted workspace holds the name | Apply again (it is recovered) or delete it with `--force true` |
| Alert emails never arrive | Email not confirmed / in spam, or `alert_email_addresses` empty | Check the action group in the portal; send a test notification |
