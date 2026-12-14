# Azure — Container Registry (`storage/acr`)

A private Azure Container Registry (Basic by default) with the admin account disabled, Entra ID / RBAC access only, AcrPull / AcrPush role assignments from variables, and Premium options (geo-replication, zone redundancy, untagged-manifest retention) behind variables.

## What this creates

- **Container registry** `cr<project><env><random>` (`sku = "Basic"`):
  - **admin user disabled**, anonymous pull disabled: every client authenticates with Entra ID (`az acr login`, managed identities, workload identity)
  - images encrypted at rest with platform-managed keys. In azurerm 5.x the `encryption` block is only for **customer-managed keys** and is empty by default; Azure still encrypts everything
  - Premium only (ignored on Basic/Standard): **geo-replication** (`georeplication_locations`, each block sets `global_endpoint_routing_enabled`, required in 5.x), **zone redundancy**, **retention policy** for untagged manifests (7 days), dedicated data endpoints
- **Role assignments**: `AcrPull` for `acr_pull_principal_ids` (runtimes) and `AcrPush` for `acr_push_principal_ids` (CI).

## Architecture

```mermaid
flowchart LR
  ci[CI pipeline identity<br/>AcrPush] -->|docker push| acr[(cracmedevxxxx<br/>admin disabled)]
  acr -->|AcrPull| aks[AKS kubelet]
  acr -->|AcrPull| app[App Service / Container Apps<br/>managed identity]
  acr -. Premium .-> rep[(replica westus2)]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Contributor** + **User Access Administrator** (or Owner) on the resource group, for the role assignments.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.ContainerRegistry`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.ContainerRegistry
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`). Principals for the role assignments come from `foundation/rbac-identity`, `compute/*` or `cicd/azure-devops`.
- Docker (or Podman) to push images.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `acr_pull_principal_ids` | Principal (object) IDs that get AcrPull, e.g. an App Service or Container App identity. AKS grants its kubelet AcrPull itself (compute/aks acr_id). | `list(string)` | `[]` | no |
| `acr_push_principal_ids` | Principal (object) IDs that get AcrPush, e.g. the CI identity (foundation/rbac-identity github_service_principal_object_id, or the cicd/azure-devops pipeline identity). | `list(string)` | `[]` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `georeplication_locations` | Premium only: extra regions holding a replica (not the home location), e.g. ["westus2"]. Each replica bills another Premium unit. | `list(string)` | `[]` | no |
| `global_endpoint_routing_enabled` | Premium geo-replicas: route requests through the global endpoint to the closest replica (required attribute of every georeplications block in azurerm 5.x). | `bool` | `true` | no |
| `location` | Azure region of the container registry (the home replica). | `string` | `"eastus"` | no |
| `registry_name` | Exact registry name (globally unique, 5-50 letters and digits). Null = "cr&lt;project&gt;&lt;environment&gt;&lt;random&gt;". | `string` | `null` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-acr". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.ContainerRegistry"]` | no |
| `retention_policy_in_days` | Premium only: days before untagged manifests are deleted. Basic/Standard: clean up with az acr run --cmd "acr purge ..." (see README). | `number` | `7` | no |
| `sku` | Registry tier. Basic (~$5/month, 10 GiB) is enough to practice; Standard (~$20, 100 GiB); Premium (~$50, 500 GiB) adds geo-replication, private endpoints, zone redundancy and retention policies. | `string` | `"Basic"` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `zone_redundancy_enabled` | Premium only: spread the registry (and its replicas) across availability zones. Cannot be changed after creation. | `bool` | `false` | no |

## Outputs

| Name | Description |
|------|-------------|
| `acr_id` | Resource ID of the registry. Input acr_id for compute/aks, compute/app-service and compute/container-apps: terraform output -raw acr_id |
| `acr_name` | Name of the registry (az acr login --name &lt;acr_name&gt;). |
| `login_server` | Login server for image references: &lt;login_server&gt;/&lt;repository&gt;:&lt;tag&gt;. |
| `resource_group_name` | Resource group of the registry. |
| `role_assignment_ids` | IDs of the AcrPull / AcrPush role assignments, keyed by pull-&lt;id&gt; / push-&lt;id&gt;. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/storage/acr
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan

ACR=$(terraform output -raw acr_name)
az acr login --name "$ACR"   # your user needs AcrPush (or Owner/Contributor) on the registry
docker tag nginx:alpine "$(terraform output -raw login_server)/samples/nginx:1"
docker push "$(terraform output -raw login_server)/samples/nginx:1"
# or build in Azure without local Docker:
az acr build --registry "$ACR" --image samples/app:1 .
```

Hand-offs and principals:

```bash
terraform output -raw acr_id   # acr_id in compute/aks, compute/app-service, compute/container-apps
cd ../../foundation/rbac-identity && terraform output -raw github_service_principal_object_id   # acr_push_principal_ids
cd ../../compute/app-service && terraform output -raw principal_id                               # acr_pull_principal_ids
```

Retention on Basic/Standard (no retention policy): purge old tags with an ACR task, e.g. daily:

```bash
az acr task create --name purge --registry "$ACR" --schedule "0 3 * * *" --context /dev/null \
  --cmd 'acr purge --filter "samples/.*:.*" --ago 30d --untagged --keep 5'
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Basic registry (10 GiB included) | on | ~$5 |
| Standard registry (100 GiB included) | off | ~$20 |
| Premium registry (500 GiB included) | off | ~$50 |
| Each Premium geo-replica | off | ~$50 |
| Extra storage above the included amount | on | $0.003 / GiB / day |
| `az acr build` / tasks | on use | ~$0.0001 / second |
| **Total (defaults)** | | **≈ $5** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroying the registry deletes every image in it. Folders that reference `acr_id` (AKS role assignment, App Service / Container Apps image) should be destroyed or repointed first.

## Security notes

- Secure by default: admin user and anonymous pull disabled, so only Entra ID identities with `AcrPull` / `AcrPush` get in; images are encrypted at rest.
- Give runtimes **AcrPull** only and CI **AcrPush** only; never hand out Owner/Contributor for image access.
- Basic/Standard registries always have a public endpoint (checkov CKV_AZURE_139 skipped); access still requires Entra ID. For network isolation use Premium with a private endpoint and `public_network_access_enabled = false`.
- Scan images: enable Microsoft Defender for Containers on the subscription, or scan in CI (Trivy) before pushing.
- For production: Premium with `zone_redundancy_enabled = true`, retention policy, geo-replication near your clusters, and signed images (Notation).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `AlreadyInUse` / registry name taken | Names are global | Leave `registry_name = null` (random suffix) |
| `unauthorized: authentication required` on push | Not logged in, or no AcrPush | `az acr login --name <acr>`; add your principal to `acr_push_principal_ids` |
| Pods `ImagePullBackOff` / `401` | Kubelet identity has no AcrPull | Set `acr_id` in `compute/aks` (grants AcrPull to the kubelet) |
| Validation error on `georeplication_locations` | Geo-replication needs Premium | Set `sku = "Premium"` |
| `The registry is in the process of being deleted` | Name recently deleted | Wait a few minutes or use another name |
| `ZoneRedundancyCannotBeChanged` | Zone redundancy is fixed at creation | Recreate the registry (or a replica) to change it |
