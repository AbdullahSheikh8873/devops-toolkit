# Azure — Managed identity, RBAC and GitHub OIDC (`foundation/rbac-identity`)

Creates a user-assigned managed identity for your workloads, role assignments from a list, an example least-privilege custom role, and (optionally) an Entra ID app registration that GitHub Actions signs in to with OIDC instead of a client secret.

## What this creates

- **User-assigned managed identity** `id-<project>-<env>-<identity_name>`. Attach it to VMs, App Service, Container Apps or AKS pods (workload identity).
- **Role assignments** from `role_assignments` (scope + role name + principal). Without a `principal_id` the assignment goes to the managed identity.
- **Custom role example** `VM Operator (<project>-<env>)` (`create_custom_role`, default on): read, start, restart, stop and deallocate VMs, assignable only in the resource group, assigned to the managed identity.
- **Federated credentials on the managed identity** from `identity_federated_credentials` (e.g. AKS workload identity), created with `azurerm_federated_identity_credential` and `user_assigned_identity_id` (azurerm 5.x: `parent_id` was removed).
- **GitHub Actions OIDC** (`enable_github_oidc`, default off), with the `azuread` provider:
  - Entra **app registration** + **service principal** `<project>-<env>-github-actions`, owned by you
  - **federated identity credentials** for `github_branches` (default `main`), `github_environments` and, optionally, pull requests
  - role assignments for the service principal from `github_role_assignments`
  - optionally the same GitHub subjects on the managed identity (`add_github_subjects_to_identity`)

## Architecture

```mermaid
flowchart LR
  gha[GitHub Actions<br/>OIDC token] -->|federated credential| app[Entra app registration<br/>+ service principal]
  app -->|github_role_assignments| rg[(Resource group / scope)]
  id[User-assigned<br/>managed identity] -->|role_assignments| scopes[(Scopes)]
  id -->|VM Operator custom role| rg
  aks[AKS service account] -. "identity_federated_credentials" .-> id
  workloads[VM / App Service / Container App] -. attach .-> id
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions:
  - **Owner** or **User Access Administrator** + **Contributor** on the resource group (role assignments and the custom role need `Microsoft.Authorization/*/write`). Role assignments to other scopes need the same rights there.
  - `enable_github_oidc = true`: Entra role **Application Developer** (or a tenant where users may register apps).
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.ManagedIdentity`** (role assignments live in the always-registered `Microsoft.Authorization`). Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.ManagedIdentity
  ```

- Apply first: `foundation/resource-group` (or set `create_resource_group = true`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `add_github_subjects_to_identity` | Also trust the same GitHub subjects on the managed identity, so workflows can sign in as the identity instead (needs only Azure RBAC, no Entra role). | `bool` | `false` | no |
| `create_custom_role` | Create the example custom role "VM Operator (&lt;project&gt;-&lt;environment&gt;)" (read, start, restart, deallocate VMs) scoped to the resource group, and assign it to the managed identity. | `bool` | `true` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `custom_role_actions` | Actions allowed by the custom role. Keep it narrow: no wildcards on write/delete. | `list(string)` | `[ "Microsoft.Compute/virtualMachines/read", "Microsoft.Compute/virtualMachines/instanceView/read", "Microsoft.Compute/virtualMachines/start/action", "Microsoft.Compute/virtualMachines/restart/action", "Microsoft.Compute/virtualMachines/deallocate/action", "Microsoft.Compute/virtualMachines/powerOff/action", ]` | no |
| `enable_github_oidc` | Create an Entra app registration + service principal that GitHub Actions can sign in as with OIDC (no client secret). Needs the Entra Application Developer role or higher. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `github_allow_pull_requests` | Let pull_request workflows sign in (subject repo:&lt;org&gt;/&lt;repo&gt;:pull_request). Only grant them read-only roles. | `bool` | `false` | no |
| `github_branches` | Branches whose workflows may sign in (subject repo:&lt;org&gt;/&lt;repo&gt;:ref:refs/heads/&lt;branch&gt;). | `list(string)` | `["main"]` | no |
| `github_environments` | GitHub environments whose jobs may sign in (subject repo:&lt;org&gt;/&lt;repo&gt;:environment:&lt;name&gt;). Jobs that use an environment present this subject instead of the branch one. | `list(string)` | `[]` | no |
| `github_org` | GitHub organization or user that owns the repository (case-sensitive in the token subject). | `string` | `null` | no |
| `github_repo` | GitHub repository name, without the organization. | `string` | `null` | no |
| `github_role_assignments` | Roles for the GitHub Actions service principal, e.g. Contributor on one resource group. Keep scopes as narrow as possible. | `list(object({ scope = string role_definition_name = string }))` | `[]` | no |
| `identity_federated_credentials` | Federated identity credentials on the managed identity, keyed by name. Example for AKS workload identity: issuer = the cluster oidc_issuer_url, subject = "system:serviceaccount:&lt;namespace&gt;:&lt;service account&gt;". | `map(object({ issuer = string subject = string audience = optional(list(string), ["api://AzureADTokenExchange"]) }))` | `{}` | no |
| `identity_name` | Role of the user-assigned managed identity, used in its name: id-&lt;project&gt;-&lt;environment&gt;-&lt;identity_name&gt;. | `string` | `"app"` | no |
| `location` | Azure region for the managed identity (and the resource group, if created). | `string` | `"eastus"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-identity". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.ManagedIdentity"]` | no |
| `role_assignments` | Role assignments to create. principal_id null = the managed identity of this folder. principal_type (User, Group, ServicePrincipal) avoids replication-delay errors for new principals. Scopes come from other folders, e.g. terraform output -json resource_group_ids. | `list(object({ scope = string role_definition_name = string principal_id = optional(string) principal_type = optional(string) description = optional(string) }))` | `[]` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `custom_role_definition_id` | Resource ID of the example custom role (null when create_custom_role = false). |
| `github_client_id` | Client ID of the GitHub Actions app registration (AZURE_CLIENT_ID for azure/login). Null unless enable_github_oidc = true. |
| `github_federated_subjects` | Token subjects GitHub Actions may sign in with. |
| `github_service_principal_object_id` | Object ID of the GitHub Actions service principal, for role assignments elsewhere (e.g. state_contributor_principal_ids in 00-backend). |
| `identity_client_id` | Client ID of the managed identity (AZURE_CLIENT_ID for SDKs, azure.workload.identity/client-id annotation on AKS). |
| `identity_id` | Resource ID of the user-assigned managed identity. Attach it to VMs, App Service, Container Apps or AKS workloads. |
| `identity_name` | Name of the user-assigned managed identity. |
| `identity_principal_id` | Object (principal) ID of the managed identity, for role assignments in other folders. |
| `resource_group_name` | Resource group of the managed identity. |
| `role_assignment_ids` | IDs of the role assignments from var.role_assignments, keyed by "&lt;scope&gt;\|&lt;role&gt;\|&lt;principal&gt;". |
| `subscription_id` | Subscription the resources were deployed to (AZURE_SUBSCRIPTION_ID for azure/login). |
| `tenant_id` | Entra ID tenant ID (AZURE_TENANT_ID for azure/login). |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/foundation/rbac-identity
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, role_assignments
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Inputs from other folders:

```bash
cd ../resource-group && terraform output -json resource_group_names   # resource_group_name
cd ../resource-group && terraform output -json resource_group_ids     # scopes for role_assignments
cd ../../compute/aks && terraform output -raw oidc_issuer_url         # issuer for identity_federated_credentials
```

### GitHub Actions

Set `enable_github_oidc = true`, `github_org`, `github_repo` and `github_role_assignments`, apply, then store these as GitHub **variables** (they are not secrets):

```bash
terraform output -raw github_client_id   # AZURE_CLIENT_ID
terraform output -raw tenant_id          # AZURE_TENANT_ID
terraform output -raw subscription_id    # AZURE_SUBSCRIPTION_ID
```

```yaml
permissions:
  id-token: write
  contents: read
steps:
  - uses: azure/login@v2
    with:
      client-id: ${{ vars.AZURE_CLIENT_ID }}
      tenant-id: ${{ vars.AZURE_TENANT_ID }}
      subscription-id: ${{ vars.AZURE_SUBSCRIPTION_ID }}
```

A job that uses `environment: production` presents the subject `repo:<org>/<repo>:environment:production`, so add the environment to `github_environments`. For Terraform in CI, also add the output `github_service_principal_object_id` to `state_contributor_principal_ids` in `00-backend`.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| User-assigned managed identity | on | $0 |
| Role assignments, custom role | on | $0 |
| Entra app registration / service principal | off | $0 |
| **Total (defaults)** | | **$0** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- Detach the identity from VMs, apps and clusters first, otherwise those resources lose access.
- A deleted app registration stays in the Entra **Deleted applications** list for 30 days. Purge it there if you need the display name again right away.
- Custom role deletion fails while any assignment of it exists anywhere; remove assignments made outside this folder first.

## Security notes

- No secrets anywhere: workloads use the managed identity, GitHub uses OIDC federated credentials.
- Scope roles narrowly (resource group or single resource), prefer data-plane roles (e.g. `Key Vault Secrets User`, `Storage Blob Data Reader`) over `Contributor`, and never give pull-request workflows write roles.
- The token subject pins the exact repo and branch/environment. Protect the branch and use GitHub environments with required reviewers for production roles.
- The custom role has no wildcard actions; review `custom_role_actions` before adding more.
- Federated credentials on the managed identity trust whatever issuer you configure: only use issuers you control (your AKS cluster, GitHub).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `PrincipalNotFound` on a role assignment | New principal not yet replicated in Entra ID | Set `principal_type`, or re-run apply after a minute |
| `AuthorizationFailed ... roleAssignments/write` | Caller is not Owner / User Access Administrator on the scope | Use a privileged identity, or ask an admin |
| `RoleDefinitionWithSameNameExists` | Another role named `VM Operator (<project>-<env>)` exists in the tenant | Change project/environment, or delete the old role |
| `Authorization_RequestDenied` creating the app | Missing Entra Application Developer role | Get the role, or use `add_github_subjects_to_identity = true` with `enable_github_oidc = false` |
| `AADSTS70021: No matching federated identity record found` in GitHub | Token subject differs from the configured ones (environment job, other branch, org/repo case) | Add the branch/environment, check `github_federated_subjects` output |
| `RoleAssignmentExists` | The same assignment already exists outside Terraform | Import it (`terraform import`) or remove the duplicate |
