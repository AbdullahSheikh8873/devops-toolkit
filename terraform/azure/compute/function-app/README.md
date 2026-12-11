# Azure — Function App, Python (`compute/function-app`)

A serverless Python Function App on the **Flex Consumption** plan (default) or the classic Linux **Consumption** plan, with its storage account, workspace-based Application Insights and a user-assigned managed identity. Includes a sample HTTP function in `src/`.

## What this creates

- **Function app** `func-<project>-<env>-<name>`, Python 3.12, Functions runtime v4, selected by `plan_type`:
  - `FlexConsumption` (default): `azurerm_function_app_flex_consumption` on an `FC1` plan, **identity-based storage** (no account keys), deployment package in the blob container `app-package`, 2048 MB instances, scale-out capped at `maximum_instance_count` (40), optional VNet integration
  - `Consumption`: `azurerm_linux_function_app` on a `Y1` plan (needs storage account keys for its content share)
  - `azurerm_function_app` was removed in azurerm 5.0; both resources used here are the current ones
- HTTPS only, TLS 1.2 minimum, FTP and basic-auth publishing disabled, remote debugging off.
- **User-assigned managed identity** `id-<project>-<env>-<name>` with **Storage Blob Data Owner**, **Storage Queue Data Contributor** and **Storage Table Data Contributor** on the storage account, created before the app so the first start already works.
- **Storage account** `st<project><name>fn<random>` (TLS 1.2, no anonymous access; shared keys disabled on Flex).
- **Application Insights** `appi-<project>-<env>-<name>` (workspace-based, **local auth disabled**: telemetry is sent with the identity's Entra ID token through `APPLICATIONINSIGHTS_AUTHENTICATION_STRING`), plus a **Log Analytics workspace** `log-<project>-<env>-<name>` (30 days, 1 GB/day cap) unless you pass `log_analytics_workspace_id`.
- **Sample code** `src/function_app.py`: `GET /api/hello?name=...` (function key) and `GET /api/health` (anonymous).

## Architecture

```mermaid
flowchart LR
  client((Client)) -->|HTTPS| func[func-acme-dev-api<br/>Python 3.12, Flex Consumption]
  func -->|managed identity| st[(Storage account<br/>host state + app-package)]
  func -->|Entra ID auth| appi[Application Insights]
  appi --> law[(Log Analytics)]
  func -. VNet integration, optional .-> snet[delegated subnet]
```

## Prerequisites

- Terraform >= 1.10, the Azure CLI and [Azure Functions Core Tools](https://learn.microsoft.com/azure/azure-functions/functions-run-local) v4 (to publish code), Python 3.12 locally.
- Sign in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Contributor** + **User Access Administrator** (or Owner) on the resource group: the folder creates role assignments.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Web`**, **`Microsoft.Storage`**, **`Microsoft.Insights`**, **`Microsoft.OperationalInsights`** and **`Microsoft.ManagedIdentity`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  for ns in Microsoft.Web Microsoft.Storage Microsoft.Insights Microsoft.OperationalInsights Microsoft.ManagedIdentity; do
    az provider register --namespace "$ns"
  done
  ```

- Flex Consumption is not offered in every region: `az functionapp list-flexconsumption-locations -o table`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `app_settings` | Extra app settings (environment variables). No secrets: use Key Vault references (@Microsoft.KeyVault(SecretUri=...)). | `map(string)` | `{}` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `instance_memory_in_mb` | Flex Consumption instance memory (512, 2048 or 4096 MB). | `number` | `2048` | no |
| `location` | Azure region of the function app (Flex Consumption is not available in every region: az functionapp list-flexconsumption-locations). | `string` | `"eastus"` | no |
| `log_analytics_workspace_id` | Existing Log Analytics workspace for Application Insights (e.g. from monitoring/log-analytics-monitor). Null = create a small workspace in this folder. | `string` | `null` | no |
| `log_retention_days` | Retention of the Log Analytics workspace created here (30 days is included in the price). | `number` | `30` | no |
| `maximum_instance_count` | Flex Consumption scale-out limit (40-1000). Caps the bill during traffic spikes. | `number` | `40` | no |
| `name` | Role of the function app, used in names: func-&lt;project&gt;-&lt;environment&gt;-&lt;name&gt; (globally unique hostname). | `string` | `"api"` | no |
| `plan_type` | FlexConsumption (recommended: serverless, identity-based storage, VNet support) or Consumption (classic Linux Y1 plan, announced for retirement; needs storage account keys). | `string` | `"FlexConsumption"` | no |
| `python_version` | Python version of the Functions runtime. | `string` | `"3.12"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-func". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `[ "Microsoft.Web", "Microsoft.Storage", "Microsoft.Insights", "Microsoft.OperationalInsights", "Microsoft.ManagedIdentity", ]` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `virtual_network_subnet_id` | Flex Consumption only: subnet delegated to Microsoft.App/environments for outbound VNet integration. Null = no VNet integration. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `application_insights_id` | Application Insights resource ID. |
| `function_app_id` | Resource ID of the function app. |
| `function_app_name` | Function app name (func azure functionapp publish &lt;name&gt;). |
| `identity_client_id` | Client ID of the app identity (set AZURE_CLIENT_ID in app settings when SDKs must pick this identity). |
| `identity_id` | User-assigned identity of the app (grant it roles on the resources your functions use). |
| `identity_principal_id` | Object ID of the app identity, for role assignments in other folders. |
| `log_analytics_workspace_id` | Log Analytics workspace behind Application Insights (created here unless passed in). |
| `plan_type` | Hosting plan in use (FlexConsumption or Consumption). |
| `resource_group_name` | Resource group of the function app. |
| `storage_account_name` | Storage account used by the Functions host. |
| `url` | Base URL of the function app. The sample exposes /api/hello (function key) and /api/health (anonymous). |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/compute/function-app
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Publish the sample code and call it:

```bash
cd src
func azure functionapp publish "$(terraform -chdir=.. output -raw function_app_name)" --python
curl -s "$(terraform -chdir=.. output -raw url)/api/health"
KEY=$(az functionapp keys list -g <rg> -n "$(terraform -chdir=.. output -raw function_app_name)" --query functionKeys.default -o tsv)
curl -s "$(terraform -chdir=.. output -raw url)/api/hello?name=Ada&code=$KEY"
```

Optional inputs from other folders:

```bash
cd ../../monitoring/log-analytics-monitor && terraform output -raw log_analytics_workspace_id
cd ../../foundation/vnet && terraform output -json subnet_ids   # delegated subnet for Flex VNet integration
```

Grant the app access to other resources with the `identity_principal_id` output (e.g. Key Vault Secrets User on a vault).

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Flex Consumption executions + GB-s | on | $0 within the monthly free grant (100,000 GB-s, 250,000 executions), then $0.000026/GB-s + $0.40/million |
| Always-ready instances (not configured) | off | billed per GB-s while idle |
| Storage account (LRS, small) | on | < $1 |
| Application Insights / Log Analytics ingestion | on | first 5 GB/month free per billing account, then ≈ $2.30/GB (1 GB/day cap) |
| **Total (defaults, light use)** | | **≈ $1** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- The storage account (with the deployment package) and the workspace are deleted with the folder. A deleted Log Analytics workspace stays soft-deleted for 14 days; reuse the name with `az monitor log-analytics workspace recover`, or delete it permanently with `--force`.

## Security notes

- No secrets: storage (Flex) and Application Insights use the managed identity; Application Insights refuses key-based ingestion.
- HTTP functions use function keys by default (`AuthLevel.FUNCTION`). For user-facing APIs add Easy Auth / API Management in front.
- The classic Consumption plan needs storage account keys (Azure Files content share): prefer Flex Consumption. Microsoft has announced the retirement of the Linux Consumption plan; plan to migrate.
- For internal APIs: `virtual_network_subnet_id` plus private endpoints for the storage account, and `public_network_access_enabled = false`.
- Put secrets in Key Vault and reference them in `app_settings` as `@Microsoft.KeyVault(SecretUri=...)`.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `The subscription is not registered to use namespace 'Microsoft.Web'` | Resource Provider not registered | Keep the default `resource_providers_to_register` or `az provider register` |
| `Flex Consumption is not available in this region` / `LocationNotAvailableForResourceType` | Region without Flex | Pick a region from `az functionapp list-flexconsumption-locations` or use `plan_type = "Consumption"` |
| Functions host error `Unauthorized ... storage` right after apply | Role assignments still propagating | Wait 1–2 minutes and restart: `az functionapp restart -g <rg> -n <name>` |
| No telemetry in Application Insights | Identity lacks Monitoring Metrics Publisher (propagation) | Wait a few minutes; check `APPLICATIONINSIGHTS_AUTHENTICATION_STRING` |
| `func publish`: `Basic authentication is disabled` | Old Core Tools version | Update Azure Functions Core Tools to the latest 4.x |
| `404` on `/api/hello` after publish | Code not deployed or wrong Python version | Re-run `func azure functionapp publish ... --python`; check `python_version` |
