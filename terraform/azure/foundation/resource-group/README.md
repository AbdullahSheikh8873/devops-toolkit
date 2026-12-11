# Azure — Resource groups (`foundation/resource-group`)

Creates the resource groups that the other Azure folders deploy into, from one map variable, with optional delete locks.

## What this creates

- **Resource groups** from `resource_groups` (default: `network` and `app`), named `rg-<project>-<env>-<key>` unless you pass a `name`, in `location` unless a group overrides it. Every group gets the common tags (`Project`, `Environment`, `Owner`, `ManagedBy`) plus its own `tags`.
- **CanNotDelete management locks** on every group with `lock = true`. Resources in a locked group can still be changed, but neither the group nor anything in it can be deleted.

Every other Azure folder takes `resource_group_name` as an input, or creates its own group with `create_resource_group = true`. Use this folder when several services should share groups (e.g. one network group, one app group per environment).

## Architecture

```mermaid
flowchart LR
  tf[terraform apply] --> rg1[rg-acme-dev-network]
  tf --> rg2[rg-acme-dev-app]
  tf --> rg3[rg-acme-dev-data]
  lock[CanNotDelete lock] -.-> rg3
  rg1 -.->|resource_group_name| vnet[foundation/vnet, nsg]
  rg2 -.->|resource_group_name| compute[compute/*]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Contributor** on the subscription; locks need **Owner** or **User Access Administrator** (`Microsoft.Authorization/locks/*`).
- Resource Providers: none. `Microsoft.Resources` and `Microsoft.Authorization` are always registered, so `resource_providers_to_register` defaults to `[]`.
- Apply after `00-backend` if you want remote state.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `location` | Default Azure region for the resource groups (each group can override it). | `string` | `"eastus"` | no |
| `resource_groups` | Resource groups to create, keyed by a short role name. name defaults to "rg-&lt;project&gt;-&lt;environment&gt;-&lt;key&gt;", location to var.location. lock = true adds a CanNotDelete management lock. | `map(object({ name = optional(string) location = optional(string) lock = optional(bool, false) tags = optional(map(string), {}) }))` | `{ network = {} app = {} }` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Resource groups and locks (Microsoft.Resources, Microsoft.Authorization) are always registered, so none are needed. | `list(string)` | `[]` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `locked_resource_groups` | Keys of the resource groups that carry a CanNotDelete lock. |
| `resource_group_ids` | Resource group IDs keyed like var.resource_groups (scope for role assignments in foundation/rbac-identity). |
| `resource_group_locations` | Resource group regions keyed like var.resource_groups. |
| `resource_group_names` | Resource group names keyed like var.resource_groups. Input resource_group_name for every other Azure folder: terraform output -json resource_group_names \| jq -r .app |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/foundation/resource-group
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_groups
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Pass a group to another folder:

```bash
terraform output -json resource_group_names | jq -r .network   # -> resource_group_name for foundation/vnet
terraform output -json resource_group_names | jq -r .app       # -> resource_group_name for compute/*
terraform output -json resource_group_ids   | jq -r .app       # -> role assignment scope in foundation/rbac-identity
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Resource groups | on | $0 |
| Management locks | off | $0 |
| **Total (defaults)** | | **$0** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

Destroy the folders that deploy into these groups first, then:

```bash
terraform destroy
```

- Locked groups cannot be deleted: set `lock = false` for them, apply, then destroy.
- The azurerm provider refuses to delete a group that still contains resources Terraform does not know about (`prevent_deletion_if_contains_resources`, on by default). Delete those resources, or the folders that own them, first.

## Security notes

- Groups are the natural RBAC boundary: assign roles at group scope (see `foundation/rbac-identity`) instead of the whole subscription.
- Use `lock = true` for groups that hold production data or shared networking.
- Locks also block some operations that delete child objects (e.g. removing a storage account key or a VM disk), so plan maintenance accordingly.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `subscription ID could not be determined` | azurerm 5.x needs a subscription for plan/apply | `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)` or set `subscription_id` |
| `ScopeLocked` on destroy or when deleting a resource | A CanNotDelete lock is on the group | Set `lock = false` for that group and apply first |
| `the Resource Group still contains Resources` | Resources created outside this folder are still in the group | Destroy the folders that use the group first, or delete the leftovers |
| `AuthorizationFailed ... Microsoft.Authorization/locks/write` | Caller cannot manage locks | Use an Owner / User Access Administrator, or keep `lock = false` |
| `InvalidResourceGroupLocation` | Group already exists in another region | Use the same `location`, or a different `name` |
