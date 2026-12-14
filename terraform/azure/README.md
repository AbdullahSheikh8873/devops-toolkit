# Azure Terraform templates

26 self-contained Terraform folders for Azure (`00-backend` plus 25 service folders). Each one runs on its own: `cd` into it, copy `terraform.tfvars.example` to `terraform.tfvars`, `terraform init`, `terraform plan`, `terraform apply`. Inputs from other folders (subnet IDs, Key Vault ID, workspace ID, registry ID ...) are plain variables; each folder's README shows which `terraform output` gives them. Standards for every folder are in [CONVENTIONS.md](../../CONVENTIONS.md).

All folders use Terraform >= 1.10, the AzureRM provider `~> 5.0` (plus `random ~> 3.6` where names or passwords are generated, and `microsoft/azuredevops ~> 1.0` in `cicd/azure-devops`), default tags (`Project`, `Environment`, `Owner`, `ManagedBy`), CAF resource names, cheapest working defaults and a committed `.terraform.lock.hcl` for linux_amd64, darwin_arm64 and windows_amd64.

azurerm 5.x registers no Resource Providers automatically: every folder registers only the providers it needs (`resource_providers_to_register`, listed in its README). The subscription comes from `subscription_id`, `ARM_SUBSCRIPTION_ID` or the az CLI default; nothing in the repo contains a subscription or tenant ID.

## Index

"Depends on" lists the folders whose outputs are **required** inputs; folders in *(italics)* are optional integrations. Apart from `00-backend` and `foundation/resource-group`, every folder deploys into an existing resource group (`resource_group_name`, from `foundation/resource-group`) or creates its own with `create_resource_group = true`, and can keep its state in the `00-backend` storage account (`backend.tf.example`). Costs are rough monthly figures for the defaults in eastus with light use; see each README for the breakdown.

| Category | Service | Path | What it creates | Rough cost / month | Depends on |
|---|---|---|---|---|---|
| Bootstrap | Terraform state | [`00-backend`](00-backend/) | Storage account + container for remote state (Entra ID auth, versioning, soft delete, TLS 1.2) | ≈ $0.10 | — |
| Foundation | Resource groups | [`foundation/resource-group`](foundation/resource-group/) | Resource groups from a map, optional delete locks | $0 | — |
| Foundation | Virtual network | [`foundation/vnet`](foundation/vnet/) | VNet with subnets from a map (app, data, AKS, App Gateway, Bastion), service endpoints, delegations, optional NAT Gateway | $0 (NAT ≈ $36) | — |
| Foundation | NSGs | [`foundation/nsg`](foundation/nsg/) | NSGs with safe built-in rules (80/443, SSH from your CIDRs, deny-all), extra rules, subnet associations | $0 | `foundation/vnet` |
| Foundation | Identity & RBAC | [`foundation/rbac-identity`](foundation/rbac-identity/) | User-assigned managed identity, role assignments, example custom role, optional GitHub Actions OIDC app registration | $0 | — |
| Compute | Virtual machine | [`compute/virtual-machine`](compute/virtual-machine/) | Ubuntu 24.04 VM, SSH keys only, Trusted Launch, encrypted disk, managed identity, nginx demo | ≈ $8.40 | `foundation/vnet`, `foundation/nsg`, *(`networking/bastion`)* |
| Compute | VM Scale Set | [`compute/vmss`](compute/vmss/) | Uniform / Flexible scale set, CPU autoscale, rolling upgrades, automatic OS upgrades | ≈ $8.40 per instance | `foundation/vnet`, `foundation/nsg`, *(`networking/load-balancer`)* |
| Compute | App Service | [`compute/app-service`](compute/app-service/) | Linux plan + web app (code or container), HTTPS only, managed identity, Key Vault references, optional staging slot | ≈ $13 | *(`security/key-vault`, `storage/acr`, `foundation/vnet`)* |
| Compute | Function App | [`compute/function-app`](compute/function-app/) | Python function app on Flex Consumption (or Consumption), storage account, Application Insights, managed identity, sample function | ≈ $1 | — |
| Compute | Container Apps | [`compute/container-apps`](compute/container-apps/) | Container Apps environment + sample app, HTTPS ingress, scale to zero, managed identities, optional ACR pull | ≈ $0–1 | *(`storage/acr`, `monitoring/log-analytics-monitor`, `foundation/vnet`)* |
| Compute | AKS | [`compute/aks`](compute/aks/) | AKS with Azure CNI Overlay + Cilium, Entra ID + Azure RBAC, workload identity, auto upgrades | **≈ $55** | `foundation/vnet`, *(`storage/acr`, `monitoring/log-analytics-monitor`)* |
| Networking | Load Balancer | [`networking/load-balancer`](networking/load-balancer/) | Standard LB (public IP or internal), backend pool, probe, rules, outbound rule, optional SSH NAT rule | ≈ $22 + data | *(`foundation/vnet` for internal; backends from `compute/vmss` / `compute/virtual-machine`)* |
| Networking | Application Gateway | [`networking/application-gateway`](networking/application-gateway/) | App Gateway v2 (Standard_v2 / WAF_v2), autoscale, HTTP + optional HTTPS listener with Key Vault certificate, WAF policy | **≈ $185–195** | `foundation/vnet`, *(`security/key-vault`)* |
| Networking | Front Door | [`networking/front-door`](networking/front-door/) | Front Door Standard profile, endpoint, origin group + origin, HTTPS route, optional custom domain and WAF | ≈ $35–40 | an HTTPS origin (e.g. `compute/app-service`), *(`networking/dns-zone`)* |
| Networking | DNS zones | [`networking/dns-zone`](networking/dns-zone/) | Public zone with A / CNAME / TXT records from maps, optional private zone linked to VNets | ≈ $0.50 + queries | *(`foundation/vnet` for private links)* |
| Networking | Bastion | [`networking/bastion`](networking/bastion/) | Azure Bastion (Developer / Basic / Standard / Premium) with public IP in `AzureBastionSubnet` | **≈ $143** (Basic) | `foundation/vnet` |
| Storage | Storage account | [`storage/storage-account`](storage/storage-account/) | StorageV2, Entra ID only, TLS 1.2, deny-by-default network rules, versioning, soft delete, lifecycle policy, containers, optional private endpoint | < $1 (10 GB) | *(`foundation/vnet`, `networking/dns-zone`, `monitoring/log-analytics-monitor`)* |
| Storage | Container Registry | [`storage/acr`](storage/acr/) | ACR (Basic), admin and anonymous pull off, AcrPull / AcrPush assignments, Premium options behind variables | ≈ $5 | — |
| Database | Azure SQL | [`database/azure-sql`](database/azure-sql/) | SQL server (TLS 1.2, Entra admin, generated password in Key Vault), Basic or serverless database, firewall, TDE, auditing | ≈ $5 | *(`security/key-vault`, `storage/storage-account`, `foundation/vnet`)* |
| Database | PostgreSQL | [`database/postgresql-flexible`](database/postgresql-flexible/) | Flexible Server B1ms, public + firewall or private VNet integration, Entra auth, password in Key Vault, HA toggle | ≈ $16 | *(`security/key-vault`; private mode: delegated subnet in `foundation/vnet`)* |
| Database | Cosmos DB | [`database/cosmos-db`](database/cosmos-db/) | NoSQL account, serverless, TLS 1.2, Entra RBAC instead of keys, continuous backup, database + containers | < $1 | — |
| Database | Redis | [`database/redis-cache`](database/redis-cache/) | Azure Cache for Redis Basic C0 (TLS 1.2 only, non-SSL port off, Entra auth) or Azure Managed Redis | ≈ $16 | — |
| Security | Key Vault | [`security/key-vault`](security/key-vault/) | RBAC Key Vault, soft delete, purge protection toggle, network ACLs, role assignments, example secret, optional private endpoint | < $0.10 | *(`foundation/vnet`, `networking/dns-zone`, `monitoring/log-analytics-monitor`)* |
| Messaging | Service Bus | [`messaging/service-bus`](messaging/service-bus/) | Standard namespace (TLS 1.2), queues, topics + subscriptions, entity-scoped send / listen SAS rules, Entra roles | ≈ $10 | — |
| Monitoring | Log Analytics & Monitor | [`monitoring/log-analytics-monitor`](monitoring/log-analytics-monitor/) | Log Analytics workspace, workspace-based Application Insights, email action group, VM CPU / App Service 5xx alerts, activity log alerts, diagnostic setting example | ≈ $0–5 | *(`compute/virtual-machine`, `compute/app-service` to watch)* |
| CI/CD | Azure DevOps | [`cicd/azure-devops`](cicd/azure-devops/) | Azure DevOps project, repo + branch policies (or GitHub connection), workload identity federation service connection, variable group, CI/CD pipelines, environments with approvals | $0 | *(`storage/acr`, `compute/app-service`, `compute/aks` as deploy targets)* |

The expensive ones: **Application Gateway (≈ $185–195)**, **Bastion Basic (≈ $143; the Developer SKU is free where available)**, **AKS (≈ $55)**, Front Door, the load balancer and NAT Gateway. Run them only while practising and destroy them afterwards.

## Recommended apply order

```mermaid
flowchart LR
  backend[00-backend] --> rg[resource-group] --> id[rbac-identity]
  rg --> vnet --> nsg
  rg --> mon[log-analytics-monitor]
  mon --> kv[key-vault] --> sec[dns-zone · storage-account · acr]
  nsg --> sec
  sec --> data[azure-sql · postgresql · cosmos-db · redis · service-bus]
  data --> compute[virtual-machine · vmss · app-service · function-app · container-apps · aks]
  compute --> edge[load-balancer · application-gateway · front-door · bastion]
  edge --> alerts[log-analytics-monitor again: vm_ids / app_service_ids]
  alerts --> cicd[azure-devops]
```

1. **`00-backend`** — state storage account (local state; copy its `backend.tf` snippet into the other folders).
2. **`foundation/resource-group`** → **`foundation/rbac-identity`** (workload identity, GitHub OIDC).
3. **`foundation/vnet`** → **`foundation/nsg`** (the default subnets already include `AppGatewaySubnet` and `AzureBastionSubnet`; add delegated subnets here for App Service, Container Apps or private PostgreSQL).
4. **`monitoring/log-analytics-monitor`** — the workspace first, so later folders can send logs to `log_analytics_workspace_id`.
5. **`security/key-vault`** — before the databases and App Service, which store passwords and certificates in it.
6. **`networking/dns-zone`** (public zone, private `privatelink.*` zones), **`storage/storage-account`**, **`storage/acr`**.
7. **Data:** `database/azure-sql`, `database/postgresql-flexible`, `database/cosmos-db`, `database/redis-cache`, `messaging/service-bus`.
8. **Compute:** `compute/virtual-machine`, `compute/vmss`, `compute/app-service`, `compute/function-app`, `compute/container-apps`, `compute/aks`.
9. **Entry points:** `networking/load-balancer` (then add its backend pool to `compute/vmss`), `networking/application-gateway`, `networking/front-door` (origin = an app from step 8), `networking/bastion` (only while you need SSH).
10. **`monitoring/log-analytics-monitor` again** with `vm_ids` / `app_service_ids` set, to add the metric alerts.
11. **`cicd/azure-devops`** — needs the ACR, App Service and AKS IDs for its role assignments and pipeline variables.

**Destroy in reverse order** (CI/CD, entry points and compute first; `foundation/vnet`, `foundation/resource-group` and `00-backend` last). For folders that hold data or secrets (`00-backend`, `storage/storage-account`, `database/*`, `security/key-vault`, `messaging/service-bus`, `monitoring/log-analytics-monitor`), read the Destroy section of their README before running `terraform destroy`: some are soft-deleted and keep their name reserved for a recovery window.

## Checks

Every folder passes `terraform fmt -check`, `terraform init -backend=false` (lock file unchanged), `terraform validate`, `tflint` (repo `.tflint.hcl`, azurerm ruleset) and `checkov`; accepted checkov findings carry an inline `#checkov:skip=<id>:<reason>` and accepted tflint findings a `# tflint-ignore` with the reason above it. The Inputs/Outputs tables in each README are generated with `python3 scripts/tfdocs.py <folder>`. Nothing in this repo runs `terraform plan` or `apply` against a real subscription; applying is your call.
