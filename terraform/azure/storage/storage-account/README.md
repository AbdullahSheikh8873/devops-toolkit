# Azure — Storage account (`storage/storage-account`)

A general-purpose v2 storage account for blobs, locked down by default: Entra ID authentication only, TLS 1.2, no anonymous access, data plane deny-by-default, versioning + soft delete, a lifecycle policy, private containers from a list and an optional private endpoint.

## What this creates

- **Storage account** `st<project><env><random>` (StorageV2, Standard, LRS, Hot):
  - TLS 1.2 minimum, HTTPS only, **no anonymous blob access** (`allow_nested_items_to_be_public = false`, the azurerm 5.x default, set explicitly), infrastructure (double) encryption
  - **shared keys off** (`shared_access_key_enabled = false`): Entra ID / RBAC only; local users and SFTP off
  - **network rules default `Deny`**: only `allowed_ip_ranges`, `allowed_subnet_ids` and trusted Azure services reach the data plane
  - **blob versioning**, blob soft delete and container soft delete (7 days), last-access tracking, optional change feed
  - SAS expiration policy (1 day)
- **Private containers** from `containers` (default `data`), created with `storage_account_id` (azurerm 5.x).
- **Lifecycle management policy**: delete old versions/snapshots after 90 days; tier current blobs to Cool after 30 days without access (optional Cold tier and expiry).
- **Storage Blob Data Contributor** for the identity running Terraform and `blob_data_contributor_principal_ids`.
- Optional: **private endpoint** for `blob` with a private DNS zone group, **CanNotDelete lock**, **diagnostic logs** (StorageRead/Write/Delete) to Log Analytics.
- azurerm 5.x removed the `static_website` and `queue_properties` blocks from the account; use the separate `azurerm_storage_account_static_website` / `azurerm_storage_account_queue_properties` resources if you need them.

## Architecture

```mermaid
flowchart LR
  user[Engineer<br/>az storage --auth-mode login] -->|Entra ID, TLS 1.2| fw{Network rules<br/>default Deny}
  app[App managed identity] -->|RBAC| fw
  fw -->|allowed IPs / subnets| st[(st acme dev xxxx<br/>shared keys off)]
  vnet[VNet workloads] -. private endpoint .-> st
  st --> c[containers: data, ...<br/>versioning + soft delete]
  lc[Lifecycle policy<br/>Cool after 30 d<br/>versions 90 d] -.-> c
  st -. optional .-> law[(Log Analytics)]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Storage Account Contributor** + **User Access Administrator** (or Owner) on the resource group, for the role assignments.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Storage`** and **`Microsoft.Network`** (private endpoint). The optional diagnostic setting also needs `Microsoft.Insights`. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Storage
  az provider register --namespace Microsoft.Network
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`). Optional: `foundation/vnet` (subnets with the `Microsoft.Storage` service endpoint or for the private endpoint), `networking/dns-zone` (private zone `privatelink.blob.core.windows.net`), `monitoring/log-analytics-monitor`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `access_tier` | Default access tier of new blobs: Hot (frequent access) or Cool (cheaper storage, higher access cost). | `string` | `"Hot"` | no |
| `account_replication_type` | Redundancy. LRS is the cheapest; ZRS survives a zone outage, GZRS/RAGZRS a region outage. | `string` | `"LRS"` | no |
| `allowed_ip_ranges` | Public IPs / CIDRs allowed to reach the data plane (your office or CI egress). Empty = no public IP access at all (management via Terraform still works). | `list(string)` | `[]` | no |
| `allowed_subnet_ids` | Subnets with the Microsoft.Storage service endpoint allowed to reach the account (foundation/vnet: terraform output -json subnet_ids \| jq -r .data). | `list(string)` | `[]` | no |
| `blob_data_contributor_principal_ids` | Object IDs of users, groups or managed identities that get Storage Blob Data Contributor on the account (e.g. an app's identity). | `list(string)` | `[]` | no |
| `blob_soft_delete_retention_days` | Days a deleted blob can be restored. | `number` | `7` | no |
| `change_feed_enabled` | Blob change feed (ordered log of changes; needed for point-in-time restore and some event pipelines). Billed per change. | `bool` | `false` | no |
| `container_soft_delete_retention_days` | Days a deleted container can be restored. | `number` | `7` | no |
| `containers` | Private blob containers to create (azurerm_storage_container with storage_account_id, as azurerm 5.x requires). | `list(string)` | `["data"]` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `enable_delete_lock` | Put a CanNotDelete management lock on the account. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `enable_private_endpoint` | Create a private endpoint for the blob service (~$7.30/month + data). | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `grant_current_principal_access` | Give the identity running Terraform Storage Blob Data Contributor, so it can upload with az storage --auth-mode login right away. | `bool` | `true` | no |
| `lifecycle_delete_after_days` | Delete current blobs this many days after their last modification. Null = keep forever. | `number` | `null` | no |
| `lifecycle_prefix_match` | Container/prefix filters for the tiering rule, e.g. ["data/logs/"]. Empty = every block blob. | `list(string)` | `[]` | no |
| `lifecycle_tier_to_cold_after_days` | Move current blobs to Cold after this many days without access. Null = never. | `number` | `null` | no |
| `lifecycle_tier_to_cool_after_days` | Move current blobs to Cool after this many days without access. Null = never. | `number` | `30` | no |
| `location` | Azure region of the storage account. | `string` | `"eastus"` | no |
| `log_analytics_workspace_id` | Send blob read/write/delete logs and transaction metrics to this workspace (monitoring/log-analytics-monitor: terraform output -raw log_analytics_workspace_id). Null = off (logs are billed per GB). | `string` | `null` | no |
| `noncurrent_version_expiration_days` | Days after which old blob versions and snapshots are deleted by the lifecycle policy. | `number` | `90` | no |
| `private_dns_zone_ids` | privatelink.blob.core.windows.net zone ID(s) for the endpoint's DNS record (networking/dns-zone with private_zone_name = "privatelink.blob.core.windows.net"). Empty = manage DNS yourself. | `list(string)` | `[]` | no |
| `private_endpoint_subnet_id` | Subnet of the private endpoint (from foundation/vnet). Required when enable_private_endpoint = true. | `string` | `null` | no |
| `public_network_access_enabled` | Keep the public endpoint (still default-deny: only allowed_ip_ranges / allowed_subnet_ids get in). Set false together with enable_private_endpoint for private-only access. | `bool` | `true` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-storage". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Storage", "Microsoft.Network"]` | no |
| `sas_expiration_period` | Maximum recommended SAS lifetime (DD.HH:MM:SS); longer SAS tokens are logged. | `string` | `"01.00:00:00"` | no |
| `shared_access_key_enabled` | Allow account-key and account-SAS authentication. False = Entra ID (RBAC) only, the secure default; some tools (AzCopy with keys, SMB) need true. | `bool` | `false` | no |
| `storage_account_name` | Exact storage account name (globally unique). Null = "st&lt;project&gt;&lt;environment&gt;&lt;random&gt;", shortened to 24 chars. | `string` | `null` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `container_ids` | Resource manager IDs of the containers, keyed by name. |
| `container_urls` | Data-plane URLs of the containers, keyed by name. |
| `primary_blob_endpoint` | Blob service endpoint, e.g. https://&lt;name&gt;.blob.core.windows.net/. |
| `private_endpoint_ip` | Private IP of the blob private endpoint (null unless enable_private_endpoint = true). |
| `resource_group_name` | Resource group of the storage account. |
| `storage_account_id` | Resource ID of the storage account (scope for role assignments, target for diagnostic settings). |
| `storage_account_name` | Name of the storage account. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/storage/storage-account
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, allowed_ip_ranges
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan

# Upload with your Entra ID identity (your IP must be in allowed_ip_ranges; RBAC can take 1-2 minutes)
az storage blob upload --auth-mode login --account-name "$(terraform output -raw storage_account_name)" \
  -c data -n hello.txt -f ./hello.txt
```

Dependencies:

```bash
cd ../../foundation/vnet && terraform output -json subnet_ids | jq -r .data           # allowed_subnet_ids / private_endpoint_subnet_id
cd ../../networking/dns-zone && terraform output -raw private_dns_zone_id             # private_dns_zone_ids
cd ../../monitoring/log-analytics-monitor && terraform output -raw log_analytics_workspace_id
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Blob storage, LRS Hot (per GB; 10 GB ≈ $0.21) | on | $0.0208 / GB |
| Write / read operations | on | $0.065 / $0.005 per 10 k |
| Cool tier after 30 days (per GB) | on (lifecycle) | $0.0115 / GB |
| Versions and soft-deleted data | on | billed as normal storage until expired |
| ZRS / GZRS instead of LRS | off | ~1.25× / ~2.2× the storage price |
| Private endpoint | off | ~$7.30 + $0.01 / GB |
| Diagnostic logs to Log Analytics | off | ~$2.30 / GB ingested |
| **Total (defaults, 10 GB)** | | **< $1** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- With `enable_delete_lock = true`, set it to `false` and apply first.
- Destroying the account deletes every blob, version and soft-deleted item in it; copy what you need first (`az storage blob download-batch --auth-mode login ...`).

## Security notes

- Secure by default: Entra ID only (no account keys or local users), no anonymous access, TLS 1.2+, HTTPS only, deny-by-default network rules, infrastructure encryption, versioning and soft delete.
- Grant data access with RBAC (`Storage Blob Data Reader` / `Contributor`) on the account or a single container, never with account keys.
- For production: `account_replication_type = "ZRS"` or `"GZRS"`, `enable_private_endpoint = true` with `public_network_access_enabled = false`, `enable_delete_lock = true`, longer soft-delete retention, diagnostic logs, and a customer-managed key if your compliance needs it (checkov CKV2_AZURE_1 is skipped for the default).
- Keep `shared_access_key_enabled = false` unless a tool truly needs keys; if you enable it, rotate the keys and prefer user-delegation SAS.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `StorageAccountAlreadyTaken` | Names are global | Leave `storage_account_name = null` (random suffix) |
| `403 AuthorizationFailure` / `This request is not authorized to perform this operation` | Your IP is not in `allowed_ip_ranges`, or the request uses an account key | Add your IP (`curl -s https://ifconfig.me`); use `--auth-mode login` |
| `403 AuthorizationPermissionMismatch` | No data-plane role, or it has not propagated | Wait 1–2 minutes; add the principal to `blob_data_contributor_principal_ids` |
| `Key based authentication is not permitted on this storage account` | Tool uses shared keys | Use Entra ID, or `shared_access_key_enabled = true` |
| Private endpoint resolves to the public IP | No private DNS zone record | Set `private_dns_zone_ids` to a `privatelink.blob.core.windows.net` zone linked to the VNet |
| `ScopeLocked` on destroy | `enable_delete_lock = true` | Set it to `false`, apply, then destroy |
