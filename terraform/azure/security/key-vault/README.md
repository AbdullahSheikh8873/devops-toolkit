# Azure — Key Vault (`security/key-vault`)

A Key Vault that uses **Azure RBAC** (no access policies), with soft delete, a purge protection toggle, network ACLs, role assignments from a map, an example secret, optional audit logs and an optional private endpoint. Other folders store their generated passwords and certificates here.

## What this creates

- **Key Vault** `kv-<project>-<env>-<random>` (standard SKU):
  - **`rbac_authorization_enabled = true`** — required in azurerm 5.x (`enable_rbac_authorization` was removed); permissions are Azure role assignments
  - **soft delete** (always on, `soft_delete_retention_days` = 7) and **purge protection** toggle (`purge_protection_enabled`, off for practice)
  - **network ACLs**: trusted Azure services bypass; default action becomes **Deny** as soon as `allowed_ip_ranges` / `allowed_subnet_ids` are set
  - deployment / template deployment access off
- **Role assignments** (vault scope) from `role_assignments`, plus **Key Vault Administrator** for the identity running Terraform (`grant_current_principal_access`).
- **Example secret** `example-secret` with a generated value and a content type (`create_example_secret`), written after RBAC exists.
- Optional **private endpoint** (`vault` sub-resource) with a private DNS zone group.
- Optional **diagnostic setting**: audit logs (every secret/key/certificate access) and metrics to Log Analytics.

## Architecture

```mermaid
flowchart LR
  tf[Terraform identity<br/>Key Vault Administrator] -->|write secrets| kv[(kv-acme-dev-xxxx<br/>RBAC, soft delete)]
  app[App managed identity<br/>Key Vault Secrets User] -->|read| kv
  agw[App Gateway identity] -->|certificate| kv
  sql[database/azure-sql<br/>postgresql-flexible] -->|admin passwords| kv
  kv -. audit logs .-> law[(Log Analytics)]
  vnet[VNet] -. private endpoint .-> kv
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Key Vault Contributor** (or Contributor) **and User Access Administrator** (or Owner) on the resource group, for the role assignments.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.KeyVault`** and **`Microsoft.Network`** (private endpoint). The optional diagnostic setting also needs `Microsoft.Insights`. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.KeyVault
  az provider register --namespace Microsoft.Network
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`). Optional: `foundation/vnet`, `networking/dns-zone` (`privatelink.vaultcore.azure.net`), `monitoring/log-analytics-monitor`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `allowed_ip_ranges` | Public IPs / CIDRs allowed through the vault firewall (your office or CI egress). Setting this or allowed_subnet_ids switches the default action to Deny. | `list(string)` | `[]` | no |
| `allowed_subnet_ids` | Subnets with the Microsoft.KeyVault service endpoint allowed through the firewall (foundation/vnet: terraform output -json subnet_ids \| jq -r .data). | `list(string)` | `[]` | no |
| `create_example_secret` | Create example-secret with a generated value, to show the pattern. | `bool` | `true` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `enable_private_endpoint` | Create a private endpoint for the vault (~$7.30/month + data). | `bool` | `false` | no |
| `enabled_for_disk_encryption` | Allow Azure Disk Encryption to retrieve secrets and unwrap keys. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `grant_current_principal_access` | Give the identity running Terraform Key Vault Administrator, so it can create the example secret and other folders can write secrets (azure-sql, postgresql-flexible). | `bool` | `true` | no |
| `key_vault_name` | Exact vault name (globally unique, 3-24 chars). Null = "kv-&lt;project&gt;-&lt;environment&gt;-&lt;random&gt;". | `string` | `null` | no |
| `location` | Azure region of the key vault. | `string` | `"eastus"` | no |
| `log_analytics_workspace_id` | Send audit logs (every secret/key access) and metrics to this workspace (monitoring/log-analytics-monitor: terraform output -raw log_analytics_workspace_id). Null = off. | `string` | `null` | no |
| `private_dns_zone_ids` | privatelink.vaultcore.azure.net zone ID(s) for the endpoint's DNS record (networking/dns-zone with private_zone_name = "privatelink.vaultcore.azure.net"). Empty = manage DNS yourself. | `list(string)` | `[]` | no |
| `private_endpoint_subnet_id` | Subnet of the private endpoint (from foundation/vnet). Required when enable_private_endpoint = true. | `string` | `null` | no |
| `public_network_access_enabled` | Keep the public endpoint. Set false together with enable_private_endpoint for private-only access (Terraform must then run inside the VNet). | `bool` | `true` | no |
| `purge_protection_enabled` | Purge protection: deleted vaults and secrets cannot be purged before soft_delete_retention_days. Cannot be turned off again. Off for practice (lets you destroy and recreate); turn on for production. | `bool` | `false` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-kv". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.KeyVault", "Microsoft.Network"]` | no |
| `role_assignments` | Vault-scoped Azure RBAC assignments keyed by label, e.g. { app = { principal_id = "&lt;identity principal ID&gt;", role = "Key Vault Secrets User" } }. Roles: Key Vault Secrets User (read secrets), Key Vault Secrets Officer (manage secrets), Key Vault Crypto User, Key Vault Certificates Officer, Key Vault Reader, Key Vault Administrator. | `map(object({ principal_id = string role = string }))` | `{}` | no |
| `sku_name` | standard (software-protected keys) or premium (adds HSM-protected keys). | `string` | `"standard"` | no |
| `soft_delete_retention_days` | Days a deleted vault / secret stays recoverable (soft delete is always on). Fixed at creation. | `number` | `7` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `example_secret_id` | Versionless ID of the example secret (null when create_example_secret = false). App Service reference: @Microsoft.KeyVault(SecretUri=&lt;id&gt;). |
| `key_vault_id` | Resource ID of the vault. Input key_vault_id for compute/app-service, database/azure-sql, database/postgresql-flexible, networking/application-gateway: terraform output -raw key_vault_id |
| `key_vault_name` | Name of the vault. |
| `key_vault_uri` | Vault URI for SDKs and Key Vault references (https://&lt;name&gt;.vault.azure.net/). |
| `private_endpoint_ip` | Private IP of the vault's private endpoint (null unless enable_private_endpoint = true). |
| `resource_group_name` | Resource group of the key vault. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/security/key-vault
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan

az keyvault secret show --vault-name "$(terraform output -raw key_vault_name)" -n example-secret --query value -o tsv
terraform output -raw key_vault_id   # key_vault_id for app-service, azure-sql, postgresql-flexible, application-gateway
```

Give an app read access: add `{ principal_id = "<identity principal ID>", role = "Key Vault Secrets User" }` to `role_assignments` (for example from `compute/app-service`: `terraform output -raw principal_id`) and apply.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Vault (no fixed fee) | on | $0 |
| Secret / key operations (standard) | on | $0.03 per 10 k |
| Certificate renewals | on use | $3 per renewal |
| HSM-protected keys (premium SKU) | off | from $1 per key |
| Private endpoint | off | ~$7.30 + $0.01 / GB |
| Audit logs to Log Analytics | off | ~$2.30 / GB ingested |
| **Total (defaults)** | | **< $0.10** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- The vault is **soft-deleted**, not gone: its name stays reserved for `soft_delete_retention_days`. To reuse the name right away (only without purge protection): `az keyvault purge --name <name>`. List deleted vaults with `az keyvault list-deleted`.
- With `purge_protection_enabled = true` nobody can purge it; the name is blocked until the retention period ends.
- Destroy folders that store secrets here (azure-sql, postgresql-flexible) first, or their secrets are deleted with the vault.

## Security notes

- Secure by default: Azure RBAC only (auditable role assignments, no access policies), soft delete, generated secret values with content types, trusted-service bypass only, no deployment access.
- Least privilege: apps get **Key Vault Secrets User** on this vault only; humans get Secrets Officer when they manage secrets; Administrator only for the platform team / Terraform.
- For production: `purge_protection_enabled = true` (checkov CKV_AZURE_42 / CKV_AZURE_110), `soft_delete_retention_days = 90`, firewall with `allowed_ip_ranges` (CKV_AZURE_109) or a private endpoint with `public_network_access_enabled = false` (CKV_AZURE_189 / CKV2_AZURE_32), audit logs to Log Analytics, and expiry dates plus rotation on real secrets (CKV_AZURE_41 is skipped only for the example).
- Secret values written by Terraform are also in state: keep state in the `00-backend` account.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `403 Forbidden ... does not have secrets set permission` / `ForbiddenByRbac` on the example secret | Role assignment not propagated yet (can take a few minutes) | Run `terraform apply` again |
| `VaultAlreadyExists` / `... is already in use` | Name taken or a soft-deleted vault holds it | Leave `key_vault_name = null`, or purge the deleted vault |
| `ForbiddenByFirewall` / `Client address is not authorized` | Your IP is not in `allowed_ip_ranges` | Add it (`curl -s https://ifconfig.me`) |
| `Purge protection cannot be disabled` | Purge protection is one-way | Keep it on, or create a new vault |
| `soft_delete_retention_days` change forces nothing / is rejected | Retention is fixed at creation | Recreate the vault to change it |
| App Service Key Vault reference shows an error | App identity lacks Key Vault Secrets User, or firewall blocks it | Add the role; allow trusted services or the app's subnet |
