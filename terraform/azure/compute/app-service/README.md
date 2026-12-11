# Azure — App Service web app (`compute/app-service`)

A Linux App Service plan and web app for a code stack (Node.js, Python, .NET, Java, PHP, Go) or a container image, HTTPS only, with a managed identity, Key Vault references and an optional staging slot.

## What this creates

- **App Service plan** `asp-<project>-<env>-<name>` (`azurerm_service_plan`, Linux, **B1** by default).
- **Linux web app** `app-<project>-<env>-<name>` (`azurerm_linux_web_app`; the legacy `azurerm_app_service*` resources were removed in azurerm 5.0):
  - runtime from `runtime` (default **Node.js 22 LTS**) or a container image (`stack = "docker"`)
  - **HTTPS only**, TLS 1.2 minimum (site and SCM), HTTP/2, FTP(S) disabled, basic-auth publishing (FTP and Web Deploy) disabled, remote debugging off
  - **system-assigned managed identity**
  - `app_settings`, plus **Key Vault references** (`key_vault_references` → `@Microsoft.KeyVault(SecretUri=...)`) and a **Key Vault Secrets User** role on `key_vault_id`
  - health check on `/` (unhealthy instances are replaced), Always On (not on F1)
  - HTTP logs, detailed errors and failed-request tracing (file system, 7 days)
  - optional IP restrictions (`ip_restrictions`), outbound VNet integration (`virtual_network_subnet_id`), ACR pull with the managed identity (`acr_id`)
- Optional **staging slot** `staging` (`enable_staging_slot`, needs S1/P0v3+) with the same configuration and its own identity.

## Architecture

```mermaid
flowchart LR
  user((Users)) -->|HTTPS| app[app-acme-dev-web<br/>Linux, Node 22]
  app --- plan[asp-acme-dev-web<br/>B1]
  app -->|managed identity| kv[(Key Vault<br/>secret references)]
  app -.->|AcrPull, docker stack| acr[(ACR)]
  app -. VNet integration .-> snet[delegated subnet]
  slot[staging slot<br/>optional] -. swap .-> app
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Website Contributor** + **Web Plan Contributor** (or Contributor) on the resource group; **User Access Administrator** on the Key Vault / ACR for the role assignments.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Web`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Web
  ```

- Optional, apply first: `security/key-vault` (Key Vault with RBAC), `storage/acr`, `foundation/vnet` (subnet delegated to `Microsoft.Web/serverFarms`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `acr_id` | Azure Container Registry ID to pull images from with the managed identity (AcrPull role). Only used with runtime.stack = docker. | `string` | `null` | no |
| `app_command_line` | Startup command (e.g. "gunicorn --bind=0.0.0.0 app:app"). Null = the stack default. | `string` | `null` | no |
| `app_settings` | App settings (environment variables). Do not put secrets here: use key_vault_references. | `map(string)` | `{}` | no |
| `auto_heal_enabled` | Recycle the app worker after 20 HTTP 5xx responses within 5 minutes (at most once every 5 minutes). | `bool` | `true` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `enable_staging_slot` | Create a "staging" deployment slot for zero-downtime swaps. Needs sku_name S1, P0v3 or higher. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `health_check_path` | Path App Service probes on every instance; unhealthy instances are replaced. Null = no health check. | `string` | `"/"` | no |
| `ip_restrictions` | Inbound allow rules (CIDR or service tag, e.g. AzureFrontDoor.Backend). Empty = reachable from the internet. When set, everything else is denied. | `list(object({ name = string priority = number ip_address = optional(string) service_tag = optional(string) }))` | `[]` | no |
| `key_vault_id` | Key Vault (RBAC authorization) to grant Key Vault Secrets User on, for key_vault_references (from security/key-vault: terraform output -raw key_vault_id). Null = grant nothing. | `string` | `null` | no |
| `key_vault_references` | App settings resolved from Key Vault at runtime: setting name =&gt; versionless secret URI (https://&lt;vault&gt;.vault.azure.net/secrets/&lt;name&gt;). Needs key_vault_id for the role assignment. | `map(string)` | `{}` | no |
| `location` | Azure region of the App Service plan and web app. | `string` | `"eastus"` | no |
| `log_retention_days` | Days the App Service HTTP logs (file system) are kept. | `number` | `7` | no |
| `name` | Role of the app, used in names: asp-/app-&lt;project&gt;-&lt;environment&gt;-&lt;name&gt;. The web app name must be globally unique (it becomes &lt;name&gt;.azurewebsites.net). | `string` | `"web"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-app". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Web"]` | no |
| `runtime` | Runtime stack. stack = node, python, dotnet, java, php, go or docker. Code stacks need version (e.g. node "22-lts", python "3.13", dotnet "9.0", java "21"). docker needs docker_image_name (e.g. "nginx:1.27") and docker_registry_url (e.g. "https://index.docker.io" or "https://&lt;acr&gt;.azurecr.io"; with acr_id set, the image is pulled with the managed identity). | `object({ stack = string version = optional(string) docker_image_name = optional(string) docker_registry_url = optional(string) java_server = optional(string) java_server_version = optional(string) })` | `{ stack = "node" version = "22-lts" }` | no |
| `sku_name` | App Service plan SKU. B1 is the cheapest with Always On and VNet integration; deployment slots need S1, P0v3 or higher. | `string` | `"B1"` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `virtual_network_subnet_id` | Subnet delegated to Microsoft.Web/serverFarms for outbound VNet integration (reach private endpoints / VMs). Null = no VNet integration. | `string` | `null` | no |
| `worker_count` | Number of plan instances. Use 2+ (and zone redundancy on Premium) for production. | `number` | `1` | no |

## Outputs

| Name | Description |
|------|-------------|
| `outbound_ip_addresses` | Possible outbound IPs of the app (allow-lists on databases or external APIs). |
| `principal_id` | Object ID of the web app's system-assigned identity, for role assignments in other folders. |
| `resource_group_name` | Resource group of the plan and web app. |
| `service_plan_id` | App Service plan ID (more apps can share it). |
| `staging_slot_principal_id` | Object ID of the staging slot's system-assigned identity (null unless enable_staging_slot = true). |
| `staging_slot_url` | HTTPS URL of the staging slot (null unless enable_staging_slot = true). |
| `url` | HTTPS URL of the web app. |
| `web_app_id` | Web app resource ID. |
| `web_app_name` | Web app name (az webapp deploy --name ...). |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/compute/app-service
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, runtime
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
curl -sI $(terraform output -raw url)
```

Deploy code (basic-auth publishing is disabled, so use Entra ID through the az CLI):

```bash
zip -r app.zip .            # in your app folder
az webapp deploy --resource-group <rg> --name $(terraform output -raw web_app_name) --src-path app.zip --type zip
# slot: add --slot staging, then swap:
az webapp deployment slot swap -g <rg> -n $(terraform output -raw web_app_name) --slot staging --target-slot production
```

Inputs from other folders:

```bash
cd ../../security/key-vault && terraform output -raw key_vault_id   # key_vault_id
cd ../../storage/acr       && terraform output -raw acr_id         # acr_id
cd ../../foundation/vnet   && terraform output -json subnet_ids    # virtual_network_subnet_id
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| App Service plan **B1** Linux (1 instance) | on | $13.14 |
| F1 (free, 60 CPU min/day, no Always On) | — | $0 |
| S1 Linux (slots, autoscale) | — | $69.35 |
| P0v3 Linux | — | ≈ $62 |
| Staging slot | off | $0 extra (runs on the same plan) |
| **Total (defaults)** | | **≈ $13** |

The plan is billed per instance (`worker_count`), whether apps run or not. Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- Custom domains and certificates added outside Terraform must be removed first.
- The `azurewebsites.net` name becomes available to others again after deletion.

## Security notes

- HTTPS only, TLS 1.2+, FTP and basic-auth publishing disabled: deployments go through Entra ID.
- Secrets live in Key Vault and are read by the managed identity at runtime; nothing secret is stored in Terraform state or app settings.
- The app is public by default. Restrict inbound traffic with `ip_restrictions` (e.g. only `AzureFrontDoor.Backend`), or use a private endpoint (Premium) for internal apps.
- Add App Service Authentication (Easy Auth) or your own auth for user-facing apps; it is app-specific, so it is not configured here.
- For production: P0v3+ with `worker_count >= 2` (or zone redundancy), a staging slot for swaps, and Application Insights (`monitoring/log-analytics-monitor`).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `Website with given name ... already exists` | Web app names are global | Change `name` or `project` |
| Validation: `Deployment slots need a Standard or Premium plan` | Slot on B1 | `sku_name = "S1"` or `"P0v3"` |
| App shows `@Microsoft.KeyVault(...)` literally / Key Vault reference error | Identity lacks access, or vault uses access policies | Set `key_vault_id` (RBAC vault); wait a few minutes for the role to propagate |
| Container fails with `ImagePullFailure` from ACR right after the first apply | AcrPull role assigned after the app started | Restart the app after a minute: `az webapp restart -g <rg> -n <name>` |
| `Basic authentication is disabled` when deploying | Publishing profile / FTP deploy | Use `az webapp deploy` (Entra ID) or GitHub Actions with OIDC |
| `MissingSubscriptionRegistration ... Microsoft.Web` | Resource Provider not registered | `az provider register --namespace Microsoft.Web` |
| `The parameter LinuxFxVersion has an invalid value` | Unsupported `runtime.version` | `az webapp list-runtimes --os linux` |
