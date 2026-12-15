# Azure — Azure DevOps CI/CD (`cicd/azure-devops`)

An Azure DevOps project wired to Azure with no secrets: a Git repository with branch policies (or a GitHub connection), an Azure Resource Manager service connection that uses **workload identity federation** with a managed identity, a variable group, CI and CD pipelines, and `dev` / `prod` environments with approvals. Sample pipelines are in [`pipelines/`](pipelines/).

## What this creates

**Azure DevOps** (provider `microsoft/azuredevops`):

- **Project** (private, Git, Agile; Test Plans off).
- **Repository**: `repository_source = "azure_repos"` creates the Azure Repos repo `app` (initialized, default branch `main`) with branch policies on `main`: **minimum reviewers** (2, votes reset on push, no self-approval) and **build validation** (the CI pipeline must pass). `repository_source = "github"` creates a **GitHub service connection** instead (PAT from `TF_VAR_github_personal_access_token`).
- **Service connection** `azure-arm` (Azure Resource Manager, `WorkloadIdentityFederation`), scoped to the current subscription.
- **Variable group** `pipeline-settings` with the non-secret settings the YAML files read (ACR, App Service, AKS names), not open to all pipelines.
- **Pipelines** `app-ci` → [`pipelines/azure-pipelines-ci.yml`](pipelines/azure-pipelines-ci.yml) and `app-cd` → [`pipelines/azure-pipelines-cd.yml`](pipelines/azure-pipelines-cd.yml).
- **Environments** `dev` and `prod`. `prod` has an **approval check** (Project Administrators by default, requester cannot approve) and a **branch control check** (only `main` deploys).
- **Pipeline authorizations**: the service connection, variable group and environments are authorized for these pipelines only.

**Azure** (provider `azurerm`):

- **User-assigned managed identity** `id-<project>-<env>-ado` that the service connection signs in as, and a **federated identity credential** that trusts the issuer / subject Azure DevOps generates for this one service connection. There is no client secret and no Entra app registration.
- **Role assignments** for that identity, least privilege per target: **AcrPush** on `acr_id`, **Website Contributor** on `app_service_id`, **AKS Cluster User + AKS RBAC Writer** on `aks_cluster_id`, plus `role_assignments` (Owner / User Access Administrator are refused).

## Architecture

```mermaid
flowchart LR
  dev([Developer]) -->|PR to main<br/>2 reviewers + CI| repo[(Azure Repos: app)]
  repo -->|push to main| ci[app-ci<br/>test, docker build]
  ci -->|az acr login + push| acr[(ACR)]
  ci -->|run completed| cd[app-cd]
  cd --> envdev{{env: dev}}
  envdev -->|staging slot| app[App Service]
  envdev -->|namespace app-dev| aks[AKS]
  envdev --> envprod{{env: prod<br/>approval + main only}}
  envprod -->|swap to production| app
  envprod -->|namespace app| aks
  sc[service connection azure-arm<br/>workload identity federation] -. OIDC token .-> id[id-acme-dev-ado<br/>federated credential]
  id -. AcrPush / Website Contributor / AKS roles .-> acr & app & aks
  ci & cd -. use .-> sc
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- **Azure DevOps organization**: sign in at <https://dev.azure.com> with the Microsoft Entra account of the same tenant, choose **Create new organization**, and note its URL (`https://dev.azure.com/<org>`) for `azure_devops_org_url`. In **Organization settings → Microsoft Entra**, connect the organization to your tenant. New organizations get no free hosted parallel job until you request it (<https://aka.ms/azpipelines-parallelism-request>, a few business days) or buy one.
- **Personal access token**: user menu → **Personal access tokens → New Token**, expiry as short as practical, scopes: *Project and Team* (Read, write & manage), *Code* (Full), *Build* (Read & execute), *Service Connections* (Read, query & manage), *Variable Groups* (Read, create & manage), *Environment* (Read & manage), *Graph* (Read), *Security* (Manage, for pipeline authorizations). Pass it only as an environment variable, never in a file:

  ```bash
  export AZDO_PERSONAL_ACCESS_TOKEN="<pat>"   # read by the azuredevops provider
  ```

  You need **Project Collection Administrator** (to create projects) in the organization.
- Azure permissions: **Managed Identity Contributor** (or Contributor) on the resource group and **User Access Administrator** / **Role Based Access Control Administrator** on every deploy target for the role assignments.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.ManagedIdentity`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.ManagedIdentity
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`), and the deploy targets you pass in: `storage/acr`, `compute/app-service` (with `enable_staging_slot = true`), `compute/aks`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `azure_devops_org_url` | Azure DevOps organization URL, for example https://dev.azure.com/my-org. The PAT is read from the AZDO_PERSONAL_ACCESS_TOKEN environment variable. | `string` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `acr_id` | Container registry ID (storage/acr output acr_id). Grants AcrPush and sets ACR_NAME / ACR_LOGIN_SERVER. null = none. | `string` | `null` | no |
| `aks_cluster_id` | AKS cluster ID (compute/aks output cluster_id). Grants Cluster User + RBAC Writer and sets AKS_CLUSTER_NAME / AKS_RESOURCE_GROUP. null = none. | `string` | `null` | no |
| `allow_self_approval` | Let the author approve their own pull request and the person who queued a run approve its deployment. Keep false for teams; true only for a one-person practice organization. | `bool` | `false` | no |
| `app_service_id` | Linux web app ID (compute/app-service output web_app_id). Grants Website Contributor on the app and sets APP_SERVICE_NAME / APP_SERVICE_RESOURCE_GROUP. null = none. | `string` | `null` | no |
| `approval_timeout_minutes` | Minutes an approval waits before the deployment fails (max 43200 = 30 days). | `number` | `1440` | no |
| `approver_ids` | Azure DevOps user or group IDs that approve deployments. Empty = the project's Project Administrators group. | `list(string)` | `[]` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `default_branch` | Default branch: pipelines are built from it, branch policies protect it, and only it may deploy to approval environments. | `string` | `"main"` | no |
| `devops_project_name` | Azure DevOps project name. null = var.project. | `string` | `null` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `environments` | Azure DevOps environments keyed by name. The CD YAML deploys to dev, then prod. require_approval adds an approval check and a default-branch-only check. | `map(object({ description = optional(string, "") require_approval = optional(bool, false) }))` | `{ dev = { description = "Development: deploys automatically" } prod = { description = "Production: needs approval", require_approval = true } }` | no |
| `extra_pipeline_variables` | More non-secret variables for the variable group. Secrets belong in Key Vault, not here. | `map(string)` | `{}` | no |
| `github_personal_access_token` | GitHub fine-grained PAT for the GitHub service connection (github only). Pass it with TF_VAR_github_personal_access_token; never put it in a file. It is stored in state. | `string` | `null` | no |
| `github_repository` | GitHub repository as &lt;owner&gt;/&lt;name&gt; (github only). | `string` | `null` | no |
| `image_repository` | Container image repository name in ACR (IMAGE_REPOSITORY pipeline variable). | `string` | `"app"` | no |
| `kubernetes_namespace` | AKS namespace the CD pipeline deploys to (K8S_NAMESPACE pipeline variable); the dev stage appends -dev. | `string` | `"app"` | no |
| `location` | Azure region of the pipeline managed identity. | `string` | `"eastus"` | no |
| `min_reviewers` | Reviewers required on pull requests into the default branch (Azure Repos). 2 for teams; a one-person practice organization needs 1 plus allow_self_approval = true. | `number` | `2` | no |
| `pipeline_name_prefix` | Pipelines are named &lt;prefix&gt;-ci and &lt;prefix&gt;-cd. pipelines/azure-pipelines-cd.yml refers to &lt;prefix&gt;-ci by name (resources.pipelines.source), so change both together. | `string` | `"app"` | no |
| `project_features` | Project features to turn on or off (boards, repositories, pipelines, testplans, artifacts = enabled / disabled). Test Plans is a paid feature, so it is off. | `map(string)` | `{ testplans = "disabled" }` | no |
| `repository_name` | Name of the Azure Repos repository (azure_repos). | `string` | `"app"` | no |
| `repository_source` | azure_repos = create an Azure Repos Git repository (with branch policies); github = use an existing GitHub repository through a GitHub service connection. | `string` | `"azure_repos"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-cicd". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.ManagedIdentity"]` | no |
| `role_assignments` | More Azure roles for the pipeline identity, keyed by label (for example Reader on a resource group). Owner and User Access Administrator are refused. | `map(object({ scope = string role = string }))` | `{}` | no |
| `service_connection_name` | Name of the Azure Resource Manager service connection. The YAML files use it as azureServiceConnection, so change both together. | `string` | `"azure-arm"` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `variable_group_name` | Name of the variable group the YAML files load (- group: ...), so change both together. | `string` | `"pipeline-settings"` | no |
| `work_item_template` | Process template of the project: Agile, Basic, Scrum or CMMI. | `string` | `"Agile"` | no |

## Outputs

| Name | Description |
|------|-------------|
| `devops_project_id` | Azure DevOps project ID. |
| `devops_project_url` | Web URL of the Azure DevOps project. |
| `environment_ids` | Azure DevOps environment IDs keyed by name. |
| `pipeline_identity_client_id` | Client ID of the managed identity the service connection signs in as. |
| `pipeline_identity_principal_id` | Principal (object) ID of the pipeline identity, for extra role assignments in other folders. |
| `pipeline_ids` | Build definition IDs keyed by ci / cd. |
| `repository_clone_url` | HTTPS clone URL of the Azure Repos repository (null with GitHub). |
| `resource_group_name` | Resource group of the pipeline managed identity. |
| `service_connection_id` | ID of the Azure Resource Manager service connection. |
| `service_connection_name` | Name of the service connection (azureServiceConnection in the YAML files). |
| `variable_group_id` | ID of the pipeline variable group. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/cicd/azure-devops
export AZDO_PERSONAL_ACCESS_TOKEN="<pat>"
cp terraform.tfvars.example terraform.tfvars   # set project, owner, azure_devops_org_url, acr_id, app_service_id, aks_cluster_id
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Then put the application in the repository (Azure Repos example):

```bash
git clone "$(terraform output -raw repository_clone_url)" app && cd app
mkdir -p pipelines k8s
cp ../pipelines/azure-pipelines-ci.yml ../pipelines/azure-pipelines-cd.yml pipelines/
# add Dockerfile, the app, tests and k8s/*.yaml (Deployment/Service using image <ACR>/<IMAGE_REPOSITORY>)
git checkout -b first-commit && git add . && git commit -m "feat: app and pipelines"
git push -u origin first-commit   # open a PR to main: CI runs, 2 reviewers approve, complete it
```

The merge to `main` runs `app-ci` (test, build, push `<acr>.azurecr.io/app:<run id>`), which triggers `app-cd`: dev deploys to the App Service **staging slot** and AKS namespace `app-dev`, then **prod waits for approval** (Pipelines → Environments → prod) before it swaps staging into production and deploys AKS namespace `app`.

The names `azure-arm`, `pipeline-settings` and `app-ci` appear in both the YAML files and the variables (`service_connection_name`, `variable_group_name`, `pipeline_name_prefix`). Change them together. Only deploying to App Service or only to AKS? Delete the other job from `azure-pipelines-cd.yml`.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Azure DevOps Basic users | first 5 users | free, then ~$6 per user |
| Microsoft-hosted parallel job | 1 (free grant: 1,800 min / month, private projects) | free, extra jobs ~$40 each |
| Azure Artifacts storage | 2 GiB | free, then ~$2 per GiB |
| Managed identity, federated credential, role assignments | on | free |
| **Total (defaults)** | | **$0** (plus the resources the pipelines deploy) |

Prices are estimates for eastus. Check [Azure DevOps pricing](https://azure.microsoft.com/pricing/details/devops/azure-devops-services/) and the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
export AZDO_PERSONAL_ACCESS_TOKEN="<pat>"
terraform destroy
```

- Destroy **deletes the Azure DevOps project**: repository, pipelines, run history and work items. Clone anything you need first. Deleted projects can be restored for 28 days (Organization settings → Projects).
- The deployed apps, ACR images and AKS workloads are not touched; destroy their folders separately.

## Security notes

- No secrets anywhere: the service connection uses workload identity federation with a user-assigned managed identity, so there is no client secret to leak or rotate. The Azure DevOps PAT exists only in `AZDO_PERSONAL_ACCESS_TOKEN`. The GitHub PAT (GitHub option only) is passed as `TF_VAR_github_personal_access_token` and is stored in state, so keep state in the `00-backend` account.
- Least privilege: the pipeline identity gets only AcrPush on the registry, Website Contributor on the one app, and AKS user + RBAC Writer on the cluster. Owner and User Access Administrator are refused by validation. The service connection, variable group and environments are authorized per pipeline (no "grant access to all pipelines").
- Changes to `main` need a pull request with 2 reviewers who are not the author (checkov CKV2_ADO_1) and a green CI build. Production needs an approval and must come from `main`.
- One-person practice organization: set `min_reviewers = 1` and `allow_self_approval = true` (checkov then reports CKV2_ADO_1), never for a team.
- The PAT is a user credential with wide scopes: give it a short expiry, and for automation use a service account (or a managed identity with Entra-authenticated Azure DevOps access) instead of a personal account.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `TF401019` / `VS800075: The project ... does not exist` or `401 Unauthorized` | Wrong `azure_devops_org_url`, PAT missing / expired / too few scopes | `export AZDO_PERSONAL_ACCESS_TOKEN`, check the scopes listed above |
| `No hosted parallelism has been purchased or granted` | New organization without the free grant | Request it at <https://aka.ms/azpipelines-parallelism-request> or use a self-hosted agent |
| `AADSTS70021: No matching federated identity record found` | Federated credential missing, or the service connection was renamed / recreated | Apply again so the credential matches the connection's issuer and subject |
| `AuthorizationFailed ... does not have authorization to perform action` in a pipeline | Role assignment missing or still propagating | Set `acr_id` / `app_service_id` / `aks_cluster_id` (or `role_assignments`), wait a few minutes |
| `There was a resource authorization issue: The pipeline is not valid. Job ... uses a resource which ...` | A YAML file uses a service connection, group or environment with another name | Use the names from the variables, or authorize the resource in the run's "Permit" prompt |
| `Could not find a pipeline resource with name app-ci` | `pipeline_name_prefix` changed but `source:` in the CD YAML did not | Make `source:` match `<prefix>-ci` |
| `Slot staging not found` | `compute/app-service` was applied without the slot | Set `enable_staging_slot = true` there, or deploy to production directly |
