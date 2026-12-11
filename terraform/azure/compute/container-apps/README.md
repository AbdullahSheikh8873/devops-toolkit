# Azure — Container Apps (`compute/container-apps`)

A serverless Azure Container Apps environment with a sample container app: HTTPS ingress, HTTP-based autoscaling (including scale to zero), health probes, managed identities and optional private image pulls from ACR.

## What this creates

- **Container Apps environment** `cae-<project>-<env>` (workload-profiles environment with the serverless **Consumption** profile):
  - logs to Log Analytics with **`logs_destination = "log-analytics"`** (azurerm 5.x accepts `log_analytics_workspace_id` only with it)
  - optional VNet injection (`infrastructure_subnet_id`) and internal-only load balancer
- **Log Analytics workspace** `log-<project>-<env>-ca` (30 days, 1 GB/day cap) unless you pass `log_analytics_workspace_id`.
- **Container app** `ca-<project>-<env>-<app_name>` (single revision mode):
  - image `mcr.microsoft.com/k8se/quickstart:latest` on port 80, 0.25 vCPU / 0.5 GiB
  - **ingress**: external HTTPS endpoint (HTTP is redirected; `allow_insecure_connections = false`), optional IP allow-list
  - **scale rules**: 0–3 replicas, +1 replica per 50 concurrent requests
  - liveness and readiness probes on `health_probe_path`
  - **system-assigned + user-assigned identity**; with `acr_id` the user-assigned identity gets **AcrPull** before the first revision is created, and the registry is configured to use it (no admin user, no passwords)

## Architecture

```mermaid
flowchart LR
  user((Users)) -->|HTTPS| ing[Ingress<br/>managed TLS]
  subgraph cae[cae-acme-dev, Consumption profile]
    ing --> app[ca-acme-dev-web<br/>0..3 replicas]
  end
  app -->|AcrPull, user-assigned identity| acr[(ACR, optional)]
  cae -->|logs_destination = log-analytics| law[(Log Analytics)]
  cae -. VNet injection, optional .-> snet[delegated subnet]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI (`az extension add --name containerapp` for the `az containerapp` commands).
- Sign in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Contributor** on the resource group, plus **User Access Administrator** on the ACR when `acr_id` is set.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.App`**, **`Microsoft.OperationalInsights`** and **`Microsoft.ManagedIdentity`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.App
  az provider register --namespace Microsoft.OperationalInsights
  az provider register --namespace Microsoft.ManagedIdentity
  ```

- Optional, apply first: `storage/acr`, `monitoring/log-analytics-monitor`, `foundation/vnet` (subnet delegated to `Microsoft.App/environments`, /27 or larger).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `acr_id` | Azure Container Registry ID to pull container_image from with the app's user-assigned identity (AcrPull). Null = public image. | `string` | `null` | no |
| `app_name` | Role of the container app, used in its name: ca-&lt;project&gt;-&lt;environment&gt;-&lt;app_name&gt; (max 32 chars in total). | `string` | `"web"` | no |
| `container_image` | Container image. Default: Microsoft's quickstart image (listens on port 80). ACR images look like &lt;acr&gt;.azurecr.io/app:1.0. | `string` | `"mcr.microsoft.com/k8se/quickstart:latest"` | no |
| `cpu` | vCPU per replica (Consumption: 0.25-4 in 0.25 steps; memory must be 2 GiB per vCPU). | `number` | `0.25` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `env` | Plain environment variables for the container (no secrets). | `map(string)` | `{}` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `external_ingress` | Expose the app on a public HTTPS endpoint (true) or only inside the environment (false). | `bool` | `true` | no |
| `health_probe_path` | HTTP path for the liveness and readiness probes. | `string` | `"/"` | no |
| `http_concurrent_requests` | Concurrent HTTP requests per replica before the HTTP scale rule adds a replica. | `number` | `50` | no |
| `infrastructure_subnet_id` | Subnet (/27 or larger, delegated to Microsoft.App/environments) to run the environment in your VNet. Null = Azure-managed network. | `string` | `null` | no |
| `ingress_allowed_cidrs` | If set, only these CIDRs may reach the ingress (everything else is denied). | `list(string)` | `[]` | no |
| `internal_load_balancer_enabled` | Only reachable from the VNet (needs infrastructure_subnet_id). | `bool` | `false` | no |
| `location` | Azure region of the Container Apps environment. | `string` | `"eastus"` | no |
| `log_analytics_workspace_id` | Existing Log Analytics workspace for the environment's logs (e.g. from monitoring/log-analytics-monitor). Null = create one here. | `string` | `null` | no |
| `log_retention_days` | Retention of the Log Analytics workspace created here (30 days is included in the price). | `number` | `30` | no |
| `max_replicas` | Maximum replicas (caps the bill). | `number` | `3` | no |
| `memory` | Memory per replica, matching cpu (0.25 -&gt; 0.5Gi, 0.5 -&gt; 1Gi, 1 -&gt; 2Gi, ...). | `string` | `"0.5Gi"` | no |
| `min_replicas` | Minimum replicas. 0 = scale to zero when idle (no cost, cold start on the next request). | `number` | `0` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-ca". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.App", "Microsoft.OperationalInsights", "Microsoft.ManagedIdentity"]` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `target_port` | Port the container listens on. | `number` | `80` | no |

## Outputs

| Name | Description |
|------|-------------|
| `container_app_id` | Container app resource ID. |
| `container_app_name` | Container app name (az containerapp ... --name). |
| `environment_default_domain` | Default DNS domain of the environment. |
| `environment_id` | Container Apps environment ID (deploy more apps into it). |
| `identity_client_id` | Client ID of the user-assigned identity (AZURE_CLIENT_ID for Azure SDKs in the container). |
| `identity_id` | User-assigned identity of the app (ACR pull; grant it roles for other Azure resources). |
| `log_analytics_workspace_id` | Log Analytics workspace receiving the environment's logs. |
| `resource_group_name` | Resource group of the environment and app. |
| `system_principal_id` | Object ID of the app's system-assigned identity. |
| `url` | HTTPS URL of the app (internal to the environment when external_ingress = false). |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/compute/container-apps
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
curl -s $(terraform output -raw url) | head -5
```

Roll out a new image (Terraform owns the image, so change `container_image` and apply, or for quick tests):

```bash
az containerapp update -g <rg> -n $(terraform output -raw container_app_name) --image <registry>/<image>:<tag>
az containerapp logs show -g <rg> -n $(terraform output -raw container_app_name) --follow
```

Optional inputs from other folders:

```bash
cd ../../storage/acr && terraform output -raw acr_id
cd ../../monitoring/log-analytics-monitor && terraform output -raw log_analytics_workspace_id
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Consumption profile: vCPU-s, GiB-s and requests | on | $0 within the monthly free grant (180,000 vCPU-s, 360,000 GiB-s, 2 million requests); scale to zero = no idle charge |
| 1 replica always on (`min_replicas = 1`, 0.25 vCPU / 0.5 GiB) | off | ≈ $10 (idle rate is lower than active) |
| Log Analytics ingestion | on | first 5 GB/month free per billing account, then ≈ $2.30/GB (1 GB/day cap) |
| Dedicated workload profiles (D4 and up) | off | from ≈ $100+ per instance |
| **Total (defaults, light use)** | | **≈ $0–1** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- VNet-injected environments keep the subnet busy for a few minutes after deletion; wait before destroying `foundation/vnet`.
- A deleted Log Analytics workspace stays soft-deleted for 14 days (recover it or delete it with `--force` to reuse the name).

## Security notes

- HTTPS only with managed certificates; insecure HTTP is not allowed.
- Images from ACR are pulled with a managed identity: no registry passwords or admin user.
- Add secrets with Container Apps secrets referencing Key Vault (`key_vault_secret_id` + identity) rather than plain `env` values.
- For internal services: `external_ingress = false`, or a VNet-injected environment with `internal_load_balancer_enabled = true`. Use `ingress_allowed_cidrs` to restrict a public endpoint.
- Pin image tags (or digests) instead of `latest` for production, and keep `min_replicas >= 1` where cold starts matter.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `log_analytics_workspace_id can only be set when logs_destination is log-analytics` | 5.x requires the destination | Already set here; keep `logs_destination = "log-analytics"` |
| `ManagedEnvironmentSubnetIsDelegated` / `InvalidSubnet` | Subnet not delegated or too small | Delegate it to `Microsoft.App/environments` and use /27 or larger |
| Revision fails with `ImagePullBackOff` / `UNAUTHORIZED` from ACR | AcrPull missing or still propagating, wrong login server | Check `acr_id`; wait a minute and `az containerapp revision restart` |
| `Invalid CPU / memory combination` | Memory not 2 GiB per vCPU | Use 0.25/0.5Gi, 0.5/1Gi, 1/2Gi, ... |
| `ContainerAppInvalidName` | Name over 32 chars or bad characters | Shorten `project` / `app_name` |
| App stays `Activating` / probe failures | Probes hit the wrong port or path | Fix `target_port` and `health_probe_path` |
