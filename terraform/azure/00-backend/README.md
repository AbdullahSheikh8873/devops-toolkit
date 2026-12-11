# Azure — Terraform remote state backend (`00-backend`)

Bootstraps the Storage Account that stores Terraform state for every other Azure folder in this repo. Apply it once per subscription (or per environment) before anything else that uses remote state.

## What this creates

- **Resource group** `rg-<project>-tfstate`.
- **Storage Account** `st<project>tfstate<random>` (StorageV2, Standard, LRS by default):
  - TLS 1.2 minimum, HTTPS only, no anonymous blob access, infrastructure (double) encryption
  - **shared keys disabled**: Entra ID (RBAC) is the only way in, so the backend uses `use_azuread_auth = true`
  - blob **versioning**, blob soft delete and container soft delete (30 days each)
  - lifecycle rule: old state versions are deleted after 90 days
  - optional IP allow-list (`allowed_ip_ranges`): the default network action becomes `Deny` as soon as you set it
- **Blob container** `tfstate` (private), created with `storage_account_id` (azurerm 5.x).
- **Storage Blob Data Contributor** role assignments for the identity running Terraform and for `state_contributor_principal_ids` (e.g. CI identities).
- Optional **CanNotDelete lock** on the account (`enable_delete_lock`).
- Outputs a ready-to-paste `backend "azurerm"` block.

This folder itself uses **local state** (it cannot store its state in an account that does not exist yet). The azurerm backend locks state with blob leases, so no extra lock table is needed.

## Architecture

```mermaid
flowchart LR
  dev[Engineer / CI<br/>az login, terraform init] -->|Entra ID token, TLS 1.2+| st[(Storage Account<br/>shared keys off)]
  st --> c[Container tfstate<br/>versioning + soft delete]
  dev -. "state lock = blob lease" .-> c
  rbac[Storage Blob Data Contributor] -.-> st
```

## Prerequisites

- Terraform >= 1.10 and the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli).
- Sign in and pick the subscription:

  ```bash
  az login
  az account set --subscription "<subscription name or ID>"
  export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)   # or set subscription_id in terraform.tfvars
  ```

  azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`). `subscription_id = null` falls back to `ARM_SUBSCRIPTION_ID`, then the az CLI default subscription.
- Permissions: **Owner**, or **Contributor + User Access Administrator** (the role assignments need `Microsoft.Authorization/roleAssignments/write`).
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Storage`** through `resource_providers_to_register`. Without register permission, set it to `[]` and ask an admin to run:

  ```bash
  az provider register --namespace Microsoft.Storage
  ```

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `account_replication_type` | Storage redundancy. LRS is the cheapest; use ZRS or GZRS for production state. | `string` | `"LRS"` | no |
| `allowed_ip_ranges` | Public IPs / CIDRs allowed to reach the state account (your office or CI egress IPs). Empty = reachable from any network, still Entra ID authentication only. | `list(string)` | `[]` | no |
| `blob_soft_delete_retention_days` | Days a deleted state blob (or overwritten version) can be restored. | `number` | `30` | no |
| `container_name` | Blob container that holds the state files. | `string` | `"tfstate"` | no |
| `container_soft_delete_retention_days` | Days a deleted container can be restored. | `number` | `30` | no |
| `enable_delete_lock` | Put a CanNotDelete management lock on the state account. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `grant_current_principal_access` | Give the identity running Terraform Storage Blob Data Contributor on the state account, so it can use the backend right away. | `bool` | `true` | no |
| `location` | Azure region for the state resource group and storage account. | `string` | `"eastus"` | no |
| `noncurrent_version_expiration_days` | Days after which old (noncurrent) state blob versions are deleted by a lifecycle rule. | `number` | `90` | no |
| `resource_group_name` | Name of the resource group created for the state account. Null = "rg-&lt;project&gt;-tfstate". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Storage"]` | no |
| `state_contributor_principal_ids` | Object IDs of extra users, groups, service principals or managed identities (e.g. CI) that get Storage Blob Data Contributor on the state account. | `list(string)` | `[]` | no |
| `storage_account_name` | Exact storage account name (globally unique). Null = "st&lt;project&gt;tfstate&lt;random&gt;", shortened to 24 chars. | `string` | `null` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `backend_config_example` | Ready-to-paste backend block. Replace the key with "&lt;cloud&gt;/&lt;category&gt;/&lt;service&gt;/terraform.tfstate". |
| `container_name` | Blob container that holds the state files. Use it as `container_name` in every backend.tf. |
| `location` | Region of the state account. |
| `resource_group_name` | Resource group of the state account. Use it as `resource_group_name` in every backend.tf. |
| `storage_account_id` | Resource ID of the state storage account (scope for extra role assignments). |
| `storage_account_name` | Storage account that stores Terraform state. Use it as `storage_account_name` in every backend.tf. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/00-backend
cp terraform.tfvars.example terraform.tfvars   # set project and owner
terraform init
terraform plan -out tfplan
terraform apply tfplan

terraform output -raw backend_config_example   # paste into other folders' backend.tf
```

### Bootstrap order

1. Apply this folder with local state (above). Keep `terraform.tfstate` safe; it is gitignored.
2. Role assignments can take a minute or two to reach the data plane. If the first `terraform init` in another folder returns `403 AuthorizationPermissionMismatch`, wait and retry.
3. In every other folder: `cp backend.tf.example backend.tf`, fill in the three names from `terraform output` and keep the folder's unique `key`, then `terraform init`.
4. Optional: move this folder's own state into the account — see `backend.tf.example` (`terraform init -migrate-state`).

### Backend block for every other folder

```hcl
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-<project>-tfstate"                    # terraform output -raw resource_group_name
    storage_account_name = "<storage_account_name>"                  # terraform output -raw storage_account_name
    container_name       = "tfstate"
    key                  = "azure/foundation/vnet/terraform.tfstate" # <cloud>/<category>/<service>/terraform.tfstate
    use_azuread_auth     = true                                      # required: shared keys are disabled
  }
}
```

Give CI identities access with `state_contributor_principal_ids` (object IDs, e.g. the `github_service_principal_object_id` output of `foundation/rbac-identity`).

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Blob storage, LRS Hot (state files are KB-sized, plus versions) | on | < $0.10 |
| Transactions (init / plan / apply) | on | < $0.05 |
| ZRS / GZRS instead of LRS | off | ~1.25× / ~2.2× the LRS storage price (still cents) |
| **Total (defaults)** | | **≈ $0.10** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

Destroy this folder **last**, after every folder that stores state in it.

```bash
terraform destroy
```

- If `enable_delete_lock = true`, set it to `false` and apply first (or delete the lock in the portal).
- `terraform destroy` deletes the account with every state file and version in it. Copy anything you still need first: `az storage blob download-batch --auth-mode login -d ./state-backup -s tfstate --account-name <name>`.

## Security notes

- Secure by default: Entra ID authentication only (shared keys and local users off), TLS 1.2+, HTTPS only, no anonymous access, versioning and soft delete against accidental overwrite or deletion.
- State can contain secrets. Only grant **Storage Blob Data Contributor** on this account to the people and identities that run Terraform.
- For production: set `allowed_ip_ranges` (or add a private endpoint), `account_replication_type = "ZRS"` or `"GZRS"`, and `enable_delete_lock = true`. Consider a customer-managed key and diagnostic logs once `security/key-vault` and `monitoring/log-analytics-monitor` exist.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `subscription ID could not be determined` | azurerm 5.x needs a subscription for plan/apply | `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)` or set `subscription_id` |
| `MissingSubscriptionRegistration ... Microsoft.Storage` | Resource Provider not registered and `resource_providers_to_register = []` | `az provider register --namespace Microsoft.Storage`, or keep the default list |
| `StorageAccountAlreadyTaken` | Account names are global | Leave `storage_account_name = null` (random suffix) or pick another name |
| `403 AuthorizationPermissionMismatch` on `terraform init` elsewhere | Role assignment not propagated yet, or caller has no data-plane role | Wait 1–2 minutes; add the caller to `state_contributor_principal_ids` |
| `Key based authentication is not permitted on this storage account` | Backend block without `use_azuread_auth = true` | Add `use_azuread_auth = true` to the backend block |
| `403 This request is not authorized` after setting `allowed_ip_ranges` | Your current public IP is not in the list | Add it (`curl -s https://ifconfig.me`) and apply from an allowed network |
| `ScopeLocked` on destroy | `enable_delete_lock = true` | Set it to `false`, apply, then destroy |
