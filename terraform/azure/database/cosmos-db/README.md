# Azure — Cosmos DB for NoSQL (`database/cosmos-db`)

A Cosmos DB account (NoSQL API) in **serverless** mode by default, TLS 1.2 only, **Entra ID data-plane RBAC instead of keys**, continuous point-in-time backups, one database and containers with partition keys from a map variable.

## What this creates

- **Cosmos DB account** `cosmos-<project>-<env>-<random>` (`GlobalDocumentDB`, single region `location`):
  - **serverless** capacity (`capacity_mode = "serverless"`); `provisioned` switches to autoscale throughput (and allows the free tier)
  - **`minimal_tls_version = "Tls12"`**
  - **`local_authentication_enabled = false`** (the azurerm 5.x attribute; `local_authentication_disabled` was removed): account keys and connection strings do not work, apps use Entra ID
  - `access_key_metadata_writes_enabled = false` (keys cannot change account settings)
  - consistency level `Session` (variable)
  - **continuous backup, 7-day point-in-time restore** (`backup_type`; `Periodic` and 30-day tiers available)
  - optional IP filter (`allowed_ip_ranges`), optional zone redundancy
- **SQL database** `appdb` (shared autoscale throughput in provisioned mode).
- **Containers** from `containers` (default `items` with partition key `/pk`; hierarchical keys with up to 3 paths), consistent indexing, optional TTL and unique keys.
- **Cosmos DB Built-in Data Contributor** role assignments for the identity running Terraform and `data_contributor_principal_ids`.
- Optional CanNotDelete lock.

## Architecture

```mermaid
flowchart LR
  app[App managed identity<br/>DefaultAzureCredential] -->|Entra ID token, TLS 1.2| acc[(cosmos-acme-dev-xxxx<br/>serverless, keys off)]
  dev[Engineer<br/>Data Explorer / SDK] -->|Data Contributor| acc
  acc --> db[appdb]
  db --> c1[items<br/>/pk]
  acc -. continuous backup 7 d .-> pitr[(point-in-time restore)]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **DocumentDB Account Contributor** (or Contributor) on the resource group. The data-plane role assignments need `Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments/write`, included in Contributor.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.DocumentDB`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.DocumentDB
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `allowed_ip_ranges` | IPs / CIDRs allowed to reach the account (portal access needs the Azure portal IPs too). Empty = all networks (still Entra ID authentication only when local auth is off). | `list(string)` | `[]` | no |
| `autoscale_max_throughput` | Provisioned mode: maximum autoscale RU/s shared by the database's containers (scales between 10% and 100%). 1000 = 100-1000 RU/s. | `number` | `1000` | no |
| `backup_type` | Backup policy: Continuous7Days (point-in-time restore for 7 days, no backup storage charge), Continuous30Days (paid), or Periodic (every 4 h, 8 h retention). | `string` | `"Continuous7Days"` | no |
| `capacity_mode` | serverless: pay per request unit consumed, no minimum (best for dev and spiky traffic, single region). provisioned: autoscale throughput on the database (steady traffic, multi-region). | `string` | `"serverless"` | no |
| `consistency_level` | Default consistency: Session (read-your-writes per client, the usual choice), Eventual, ConsistentPrefix, BoundedStaleness or Strong. | `string` | `"Session"` | no |
| `containers` | Containers keyed by name. partition_key_paths: one path (e.g. ["/tenantId"]) or up to 3 for hierarchical keys. default_ttl: seconds (-1 = per-item TTL, null = no expiry). Partition keys cannot be changed later. | `map(object({ partition_key_paths = list(string) default_ttl = optional(number) unique_key_paths = optional(list(list(string)), []) }))` | `{ items = { partition_key_paths = ["/pk"] } }` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `data_contributor_principal_ids` | Principal (object) IDs that get the Cosmos DB Built-in Data Contributor role (read/write items), e.g. an app's managed identity. | `list(string)` | `[]` | no |
| `database_name` | SQL (NoSQL API) database name. | `string` | `"appdb"` | no |
| `enable_delete_lock` | Put a CanNotDelete management lock on the account. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `free_tier_enabled` | Provisioned mode only: Cosmos DB free tier (first 1000 RU/s and 25 GB free). One free-tier account per subscription; cannot be changed after creation. | `bool` | `false` | no |
| `grant_current_principal_access` | Give the identity running Terraform the Data Contributor role, so you can use Data Explorer / SDKs with Entra ID right away. | `bool` | `true` | no |
| `local_authentication_enabled` | Allow account keys / connection strings. False = Entra ID (data-plane RBAC) only, the secure default; apps use managed identities with the Data Contributor role. | `bool` | `false` | no |
| `location` | Azure region of the Cosmos DB account (first geo location). | `string` | `"eastus"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-cosmos". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.DocumentDB"]` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `zone_redundant` | Spread the region's replicas across availability zones (extra cost on provisioned throughput; fixed at creation). | `bool` | `false` | no |

## Outputs

| Name | Description |
|------|-------------|
| `account_id` | Resource ID of the Cosmos DB account (target for diagnostic settings). |
| `account_name` | Name of the Cosmos DB account. |
| `capacity_mode` | serverless or provisioned. |
| `container_names` | Names of the containers. |
| `database_name` | Name of the SQL database. |
| `endpoint` | Account endpoint for SDKs (https://&lt;name&gt;.documents.azure.com:443/). Authenticate with DefaultAzureCredential. |
| `resource_group_name` | Resource group of the Cosmos DB account. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/database/cosmos-db
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan                          # ~5-10 minutes
```

Use it from code with Entra ID (no keys), e.g. Python:

```python
from azure.identity import DefaultAzureCredential
from azure.cosmos import CosmosClient

client = CosmosClient("<terraform output -raw endpoint>", credential=DefaultAzureCredential())
items = client.get_database_client("appdb").get_container_client("items")
items.upsert_item({"id": "1", "pk": "demo", "hello": "world"})
```

Grant an app access: add its managed identity's principal ID to `data_contributor_principal_ids` (e.g. `compute/app-service`: `terraform output -raw principal_id`) and apply.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Serverless request units | on | $0.25 per million RU (a 1 KB point read = 1 RU) |
| Storage (transactional) | on | $0.25 / GB |
| Continuous backup, 7-day tier | on | $0 (restores are billed) |
| Provisioned autoscale, 1000 RU/s max (100–1000 RU/s) | off | from ~$8.76 at 100 RU/s to ~$87.60 at full scale |
| Free tier (provisioned only, 1000 RU/s + 25 GB) | off | −$58 |
| Continuous 30-day backup | off | ~$0.20 / GB |
| **Total (defaults, light dev use)** | | **< $1** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- With `enable_delete_lock = true`, set it to `false` and apply first.
- Deleting the account deletes all data; with continuous backup a deleted account can be restored within the retention window with a self-service restore (`az cosmosdb restore`).

## Security notes

- Secure by default: TLS 1.2+, **keys disabled** (Entra ID RBAC only), keys cannot change metadata, data encrypted at rest with service-managed keys, continuous backup.
- Grant the narrowest data role: **Built-in Data Reader** (`00000000-0000-0000-0000-000000000001`) for read-only apps, Data Contributor for writers. Control-plane roles (Contributor) do not give data access.
- The public endpoint is open to all networks by default (checkov CKV_AZURE_99 / CKV_AZURE_101 skipped); without keys, an attacker still needs an Entra identity with a data role. For production set `allowed_ip_ranges` or add a private endpoint, consider a customer-managed key (CKV_AZURE_100) and `zone_redundant = true`.
- checkov CKV_AZURE_140 is skipped only because checkov 3.4 reads the removed `local_authentication_disabled` attribute; local auth is actually off.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `Local Authorization is disabled. Use an AAD token` | Client uses a key / connection string | Use `DefaultAzureCredential`, or `local_authentication_enabled = true` (not recommended) |
| `Request blocked by Auth ... does not have required RBAC permissions` | Principal lacks a data-plane role | Add it to `data_contributor_principal_ids`; RBAC takes a few minutes |
| Data Explorer in the portal shows nothing | Portal uses your Entra identity: no data role, or your IP is filtered | `grant_current_principal_access = true`; add the portal IPs to `allowed_ip_ranges` |
| `Serverless accounts do not support ... throughput` | Throughput set in serverless mode | Handled: throughput is only set when `capacity_mode = "provisioned"` |
| `DatabaseAccountNameAlreadyExists` | Names are global | The random suffix avoids this; re-run apply |
| Changing a partition key forces a new container | Partition keys are immutable | Create a new container and migrate the data |
