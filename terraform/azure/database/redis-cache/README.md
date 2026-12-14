# Azure — Redis cache (`database/redis-cache`)

An Azure Cache for Redis (`azurerm_redis_cache`, Basic C0 by default) that only accepts TLS 1.2 on port 6380 (the plain-text port is closed), with Entra ID authentication on. A `cache_type` switch creates **Azure Managed Redis** (`azurerm_managed_redis`) instead: Microsoft's newer service and successor of Azure Cache for Redis.

> **Service lifecycle:** Microsoft has announced the retirement of Azure Cache for Redis in favour of Azure Managed Redis. Check the current retirement and new-cache-creation dates for your subscription on Microsoft Learn before choosing `redis_cache`; for new production workloads use `cache_type = "managed_redis"`.

## What this creates

- `cache_type = "redis_cache"` (default): **Azure Cache for Redis** `redis-<project>-<env>-<random>`
  - `Basic` C0 (250 MB, single node) — `sku_name` / `capacity` up to Standard and Premium (zones only on Premium)
  - **`minimum_tls_version = "1.2"`**, **`non_ssl_port_enabled = false`** (port 6379 closed; azurerm 5.x name)
  - **Entra ID authentication** on (`active_directory_authentication_enabled`), access keys optional (`access_keys_authentication_enabled`)
  - **Data Owner** access policy assignments for the identity running Terraform and `data_owner_principal_ids`
  - eviction policy `volatile-lru`, patching window Sunday 02:00 UTC
- `cache_type = "managed_redis"`: **Azure Managed Redis** with the same name
  - `Balanced_B0` SKU, HA off for dev (`managed_redis_high_availability_enabled`)
  - TLS-only client protocol (`Encrypted`), `EnterpriseCluster` clustering (one endpoint), `VolatileLRU` eviction, port 10000
  - Entra ID access policy assignments for the same principals

## Architecture

```mermaid
flowchart LR
  app[App managed identity<br/>Entra token] -->|TLS 1.2 :6380| redis[(redis-acme-dev-xxxx<br/>Basic C0)]
  dev[Engineer<br/>redis-cli --tls] -->|key or token| redis
  plain[Plain-text :6379] -. closed .-x redis
  alt[(cache_type = managed_redis<br/>Azure Managed Redis :10000)]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Redis Cache Contributor** (or Contributor) on the resource group.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Cache`** (both cache types). Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Cache
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`).
- `redis-cli` 6+ built with TLS to connect.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `access_keys_authentication_enabled` | Allow access-key authentication besides Entra ID. True keeps redis-cli with a key working; set false for Entra ID only (clients need token support). | `bool` | `true` | no |
| `cache_type` | redis_cache: Azure Cache for Redis (azurerm_redis_cache, Basic C0 default). managed_redis: Azure Managed Redis (azurerm_managed_redis), Microsoft's successor service; use it for new production workloads. | `string` | `"redis_cache"` | no |
| `capacity` | Size within the tier: C0 (250 MB) to C6 (53 GB) for Basic/Standard, P1-P5 for Premium. | `number` | `0` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `data_owner_principal_ids` | Object IDs (users, groups, managed identities) that get Entra ID data access (Data Owner access policy), e.g. an app's managed identity. | `list(string)` | `[]` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `grant_current_principal_access` | Give the identity running Terraform Entra ID data access, so you can connect with a token right away. | `bool` | `true` | no |
| `location` | Azure region of the cache. | `string` | `"eastus"` | no |
| `managed_redis_high_availability_enabled` | Replicate Azure Managed Redis across nodes for the SLA (doubles the cost). Off for dev. | `bool` | `false` | no |
| `managed_redis_sku_name` | Azure Managed Redis SKU, e.g. Balanced_B0 (smallest), Balanced_B1, MemoryOptimized_M10, ComputeOptimized_X3. | `string` | `"Balanced_B0"` | no |
| `maxmemory_policy` | Eviction policy when memory is full: volatile-lru (evict keys with a TTL, the Azure default), allkeys-lru (pure cache), noeviction, ... | `string` | `"volatile-lru"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-redis". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Cache"]` | no |
| `sku_name` | Tier: Basic (single node, no SLA, the cheapest), Standard (replicated, SLA) or Premium (clustering, persistence, zones, VNet). | `string` | `"Basic"` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `zones` | Premium only: availability zones of the cache nodes. Empty = no zone. | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
|------|-------------|
| `cache_id` | Resource ID of the cache (target for diagnostic settings and metric alerts). |
| `cache_name` | Name of the cache. |
| `cache_type` | redis_cache or managed_redis. |
| `hostname` | Host name clients connect to. |
| `port` | TLS port (6380 for Azure Cache for Redis, 10000 for Azure Managed Redis). Plain-text ports are closed. |
| `resource_group_name` | Resource group of the cache. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/database/redis-cache
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan                          # Azure Cache for Redis takes ~15-20 minutes

HOST=$(terraform output -raw hostname); PORT=$(terraform output -raw port)
# With an access key (access_keys_authentication_enabled = true):
KEY=$(az redis list-keys -g "$(terraform output -raw resource_group_name)" -n "$(terraform output -raw cache_name)" --query primaryKey -o tsv)
redis-cli -h "$HOST" -p "$PORT" --tls -a "$KEY" PING
# With Entra ID (user name = your object ID, password = token):
redis-cli -h "$HOST" -p "$PORT" --tls --user "$(az ad signed-in-user show --query id -o tsv)" \
  -a "$(az account get-access-token --resource https://redis.azure.com --query accessToken -o tsv)" PING
```

Give an app access: add its managed identity's principal ID to `data_owner_principal_ids` and connect with the Microsoft.Azure.StackExchangeRedis / redis-entraid client libraries.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Azure Cache for Redis Basic C0 (250 MB) | on | ~$16 |
| Standard C0 (replica + SLA) | off | ~$40 |
| Premium P1 (6 GB, clustering, zones) | off | ~$400 |
| Azure Managed Redis Balanced_B0, no HA (`cache_type = "managed_redis"`) | off | ~$13–25 (check the calculator; HA doubles it) |
| **Total (defaults)** | | **≈ $16** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy   # ~10-15 minutes
```

Everything in the cache is lost (Basic has no persistence).

## Security notes

- Secure by default: TLS 1.2+ only, plain-text port closed, Entra ID authentication on with per-principal access policies, data encrypted in transit and at rest.
- Disable keys once clients use Entra ID: `access_keys_authentication_enabled = false`. Keys are not output by Terraform; fetch them with `az redis list-keys` only when needed and rotate them (`az redis regenerate-keys`).
- Basic/Standard caches always have a public endpoint (checkov CKV_AZURE_89 skipped); add a private endpoint and disable public access for production, or use Azure Managed Redis with a private endpoint.
- Basic has no replica and no SLA (checkov CKV_AZURE_230 skipped). For production: Standard or Premium (zones), or Azure Managed Redis with `managed_redis_high_availability_enabled = true`.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `redis-cli` hangs or `Connection reset` | Connecting to 6379 or without TLS | Use `--tls` and port 6380 (10000 for Managed Redis) |
| `WRONGPASS invalid username-password pair` with a token | No access policy for your identity, or token for the wrong resource | `grant_current_principal_access = true`; token resource `https://redis.azure.com` |
| `NOAUTH Authentication required` | Keys disabled and no token sent | Authenticate with an Entra token, or enable keys |
| Apply takes ~20 minutes | Normal for Azure Cache for Redis provisioning | Wait; do not interrupt |
| `New caches cannot be created` / retirement notice | Azure Cache for Redis creation restricted for the subscription | Use `cache_type = "managed_redis"` |
| `capacity must be between 1 and 5` | Premium uses P1–P5 | Set `capacity` ≥ 1 for Premium |
