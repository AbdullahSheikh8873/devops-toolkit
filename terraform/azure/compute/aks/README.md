# Azure — AKS cluster (`compute/aks`)

An Azure Kubernetes Service cluster with secure, current defaults: Azure CNI Overlay powered by Cilium, Entra ID authentication with Azure RBAC for Kubernetes (no local accounts), workload identity + OIDC issuer, automatic patch and node-image upgrades, optional Container Insights and ACR pull.

> **Cost warning:** even the smallest setup bills **≈ $55/month** while it runs (one B2als_v2 node, its disk and the Standard load balancer), and **≈ $130/month** with the Standard tier SLA. Destroy the cluster when you finish practising.

## What this creates

- **AKS cluster** `aks-<project>-<env>`, latest GA Kubernetes version in the region unless you pin `kubernetes_version`, **Free** tier by default.
  - **system node pool** `system`: 1 × `Standard_B2als_v2` (2 vCPU, 4 GiB), Azure Linux, 32 GiB managed OS disk, max 110 pods (optional autoscaling and zones)
  - **network**: Azure CNI **Overlay** (`network_plugin_mode = "overlay"`), Cilium data plane and network policy, pod CIDR `192.168.0.0/16`, service CIDR `172.16.0.0/16`, nodes in `vnet_subnet_id`
  - **identity**: user-assigned control-plane identity `id-<project>-<env>-aks` with **Network Contributor** on the subnet (granted before the cluster is created); AKS creates the kubelet identity
  - **Entra ID + Azure RBAC for Kubernetes**, `local_account_disabled = true`; the identity running Terraform (and `cluster_admin_principal_ids`) gets **Azure Kubernetes Service RBAC Cluster Admin**
  - **workload identity + OIDC issuer**, both set explicitly (`true`)
  - `node_provisioning_profile { mode = "Manual" }`: this block is required in azurerm 5.x
  - auto-upgrades: `patch` channel for Kubernetes, `NodeImage` for node OS; image cleaner every 48 h
- Optional **user node pool** (`enable_user_node_pool`) with autoscaling and Spot support; the system pool then only runs critical add-ons.
- Optional **Container Insights** (`log_analytics_workspace_id`): `oms_agent` with managed-identity auth + data collection rule (`ContainerLogV2`) + association.
- Optional **AcrPull** for the kubelet identity on `acr_id`, Azure Policy add-on, Key Vault Secrets Store CSI driver (with rotation), API server IP allow-list, private cluster.

## Architecture

```mermaid
flowchart LR
  dev((kubectl<br/>Entra ID)) -->|Azure RBAC| api[AKS API server<br/>Free tier]
  subgraph snet[snet-aks]
    sys[system pool<br/>B2als_v2, Azure Linux]
    usr[user pool<br/>optional]
  end
  api --> sys
  api -.-> usr
  sys -->|overlay pods 192.168.0.0/16, Cilium| sys
  sys -->|AcrPull, kubelet identity| acr[(ACR)]
  sys -->|Container Insights, optional| law[(Log Analytics)]
  pod[Pod + service account] -. workload identity / OIDC .-> entra[Entra ID]
```

## Prerequisites

- Terraform >= 1.10, the Azure CLI, `kubectl` and `kubelogin` (`az aks install-cli`).
- Sign in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Owner**, or **Contributor + User Access Administrator**, on the resource group and the subnet (role assignments for the subnet, cluster admins and AcrPull).
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.ContainerService`**, **`Microsoft.Compute`**, **`Microsoft.Network`**, **`Microsoft.ManagedIdentity`**, **`Microsoft.Insights`** and **`Microsoft.OperationalInsights`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  for ns in Microsoft.ContainerService Microsoft.Compute Microsoft.Network Microsoft.ManagedIdentity Microsoft.Insights Microsoft.OperationalInsights; do
    az provider register --namespace "$ns"
  done
  ```

- Apply first: `foundation/vnet` (the `aks` subnet; the VNet must not overlap `pod_cidr` / `service_cidr`). Optional: `storage/acr`, `monitoring/log-analytics-monitor`, NAT Gateway in `foundation/vnet` for `outbound_type = "userAssignedNATGateway"`.
- At least 2 vCPUs of regional **Standard BS Family** quota (`az vm list-usage -l eastus -o table`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `vnet_subnet_id` | Subnet for the nodes. From foundation/vnet: terraform output -json subnet_ids \| jq -r .aks | `string` | n/a | yes |
| `acr_id` | Azure Container Registry ID; the kubelet identity gets AcrPull on it (from storage/acr: terraform output -raw acr_id). Null = no ACR. | `string` | `null` | no |
| `admin_group_object_ids` | Entra ID groups that get cluster-admin through the AKS-managed Entra integration. | `list(string)` | `[]` | no |
| `api_server_authorized_ip_ranges` | CIDRs allowed to reach the public API server (your office / VPN / CI egress). Empty = any IP (Entra ID authentication still required). | `list(string)` | `[]` | no |
| `automatic_upgrade_channel` | Cluster auto-upgrade channel: none, patch, stable, rapid or node-image. | `string` | `"patch"` | no |
| `azure_policy_enabled` | Azure Policy add-on (Gatekeeper). Free, but uses node CPU/memory: worth it on production clusters. | `bool` | `false` | no |
| `cluster_admin_principal_ids` | Extra users / groups / service principals (object IDs) that get the Azure Kubernetes Service RBAC Cluster Admin role on the cluster. | `list(string)` | `[]` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `dns_service_ip` | CoreDNS service IP inside service_cidr (not the first address). | `string` | `"172.16.0.10"` | no |
| `enable_user_node_pool` | Add a separate user node pool for application workloads (system pool then keeps CriticalAddonsOnly workloads). | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `grant_deployer_cluster_admin` | Give the identity running Terraform Azure Kubernetes Service RBAC Cluster Admin, so kubectl works right after apply (local accounts are disabled). | `bool` | `true` | no |
| `host_encryption_enabled` | Encryption at host for node disks. Needs: az feature register --namespace Microsoft.Compute --name EncryptionAtHost | `bool` | `false` | no |
| `key_vault_secrets_provider_enabled` | Secrets Store CSI driver for Azure Key Vault, with secret rotation. | `bool` | `false` | no |
| `kubernetes_version` | Kubernetes minor version, e.g. "1.34" (AKS applies the latest patch). Null = latest GA version in the region (az aks get-versions -l eastus -o table). | `string` | `null` | no |
| `location` | Azure region of the cluster (must match the subnet's VNet region). | `string` | `"eastus"` | no |
| `log_analytics_workspace_id` | Log Analytics workspace for Container Insights (from monitoring/log-analytics-monitor). Null = Container Insights off (ingestion is billed per GB). | `string` | `null` | no |
| `network_data_plane` | cilium (Azure CNI powered by Cilium, eBPF; network policy = cilium) or azure (network policy = calico). | `string` | `"cilium"` | no |
| `node_os_upgrade_channel` | Node OS upgrade channel: None, Unmanaged, SecurityPatch or NodeImage. | `string` | `"NodeImage"` | no |
| `node_provisioning_mode` | node_provisioning_profile.mode (block required in azurerm 5.x): Manual (node pools defined here) or Auto (Node Auto Provisioning / Karpenter; needs Cilium + overlay). | `string` | `"Manual"` | no |
| `oidc_issuer_enabled` | OIDC issuer for the cluster (needed by workload identity). Set explicitly although it defaults to true in azurerm 5.x. | `bool` | `true` | no |
| `outbound_type` | Egress: loadBalancer (default, AKS-managed outbound IP) or userAssignedNATGateway (the subnet's NAT Gateway from foundation/vnet). | `string` | `"loadBalancer"` | no |
| `pod_cidr` | Overlay pod CIDR (not routed in the VNet; must not overlap the VNet, peered networks or service_cidr). | `string` | `"192.168.0.0/16"` | no |
| `private_cluster_enabled` | Private API server (reachable only from the VNet / peered networks / VPN). Needs a jump host, Bastion or self-hosted CI runner. | `bool` | `false` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-aks". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `[ "Microsoft.ContainerService", "Microsoft.Compute", "Microsoft.Network", "Microsoft.ManagedIdentity", "Microsoft.Insights", "Microsoft.OperationalInsights", ]` | no |
| `service_cidr` | Kubernetes service CIDR (must not overlap the VNet or pod_cidr). | `string` | `"172.16.0.0/16"` | no |
| `sku_tier` | Control plane tier: Free (no SLA), Standard (99.9-99.95 % SLA, ~$73/month) or Premium (LTS). | `string` | `"Free"` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `system_node_pool` | System node pool. Standard_B2als_v2 (2 vCPU, 4 GiB, B-series v2) is the cheapest size that meets the AKS system pool minimum (2 vCPU, 4 GiB). Use 3 nodes across zones for production. | `object({ vm_size = optional(string, "Standard_B2als_v2") node_count = optional(number, 1) auto_scaling_enabled = optional(bool, false) min_count = optional(number, 1) max_count = optional(number, 3) os_disk_size_gb = optional(number, 32) max_pods = optional(number, 110) zones = optional(list(string), []) })` | `{}` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `user_node_pool` | User node pool settings (used when enable_user_node_pool = true). spot = true uses Spot VMs (up to ~90 % cheaper, can be evicted). | `object({ name = optional(string, "user") vm_size = optional(string, "Standard_B2als_v2") node_count = optional(number, 1) auto_scaling_enabled = optional(bool, true) min_count = optional(number, 1) max_count = optional(number, 3) os_disk_size_gb = optional(number, 32) max_pods = optional(number, 110) zones = optional(list(string), []) spot = optional(bool, false) node_labels = optional(map(string), {}) node_taints = optional(list(string), []) })` | `{}` | no |
| `workload_identity_enabled` | Microsoft Entra Workload ID: pods get Entra tokens through federated credentials (see foundation/rbac-identity). | `bool` | `true` | no |

## Outputs

| Name | Description |
|------|-------------|
| `cluster_id` | Resource ID of the AKS cluster. |
| `cluster_identity_principal_id` | Object ID of the control-plane identity (needs Network Contributor on subnets / public IPs it manages). |
| `cluster_name` | Name of the AKS cluster. |
| `get_credentials_command` | Fetch a kubeconfig that signs in with Entra ID (needs kubelogin: az aks install-cli). |
| `kubelet_identity_object_id` | Object ID of the kubelet identity (pulls images; give it AcrPull on other registries). |
| `kubernetes_version` | Kubernetes version running on the control plane. |
| `node_resource_group` | Resource group AKS manages for nodes, load balancers and disks (do not edit it by hand). |
| `oidc_issuer_url` | OIDC issuer URL, the issuer for workload identity federated credentials (foundation/rbac-identity: identity_federated_credentials). |
| `resource_group_name` | Resource group of the cluster. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/compute/aks
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, vnet_subnet_id
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan                          # ~5-10 minutes
```

Connect with Entra ID:

```bash
az aks get-credentials --resource-group <rg> --name aks-<project>-<env> --overwrite-existing
kubelogin convert-kubeconfig -l azurecli
kubectl get nodes
# or: eval "$(terraform output -raw get_credentials_command)"
```

Inputs from other folders:

```bash
cd ../../foundation/vnet && terraform output -json subnet_ids | jq -r .aks          # vnet_subnet_id
cd ../../storage/acr && terraform output -raw acr_id                                # acr_id
cd ../../monitoring/log-analytics-monitor && terraform output -raw log_analytics_workspace_id
```

Workload identity for a pod: create a federated credential on a managed identity with `foundation/rbac-identity` (`issuer` = the `oidc_issuer_url` output, `subject` = `system:serviceaccount:<namespace>:<sa>`), then annotate the service account with `azure.workload.identity/client-id: <identity client id>` and label the pod `azure.workload.identity/use: "true"`.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Control plane, Free tier | on | $0 |
| 1 × `Standard_B2als_v2` node (730 h) | on | ≈ $27.45 |
| Node OS disk (Premium SSD P4, 32 GiB) | on | $5.28 |
| Standard load balancer (outbound rule) + public IP | on | ≈ $18.25 + $3.65 |
| Standard tier (uptime SLA) | off | $73.00 |
| Container Insights ingestion | off | ≈ $2.30 / GB |
| User node pool (per B2als_v2 node; Spot ≈ 70–90 % less) | off | ≈ $27.45 + disk |
| **Total (defaults)** | | **≈ $54.63** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage. Stop a practice cluster without deleting it: `az aks stop -g <rg> -n <name>` (the load balancer and disks are still billed).

## Destroy

```bash
terraform destroy
```

- Kubernetes `Service type=LoadBalancer` and PersistentVolumes create Azure resources in the node resource group `rg-<project>-<env>-aks-nodes`; AKS deletes that group with the cluster. Delete those Services first if you want a clean, fast destroy.
- Role assignments made outside Terraform on the kubelet identity are removed with it.

## Security notes

- No local accounts: every `kubectl` call is an Entra ID identity authorized by Azure RBAC. Use `admin_group_object_ids` / `cluster_admin_principal_ids` for admins and the built-in `Azure Kubernetes Service RBAC Reader/Writer` roles (namespace scope) for everyone else.
- Pods get Azure access through workload identity federated credentials, never through client secrets.
- Cilium network policies are available: add a default-deny `NetworkPolicy` per namespace.
- For production: `api_server_authorized_ip_ranges` or `private_cluster_enabled`, `sku_tier = "Standard"`, 3 system nodes across zones, a user pool, `azure_policy_enabled = true`, Container Insights, `host_encryption_enabled` (after the feature registration) and Microsoft Defender for Containers.
- Node OS images are patched automatically (`NodeImage` channel) and Kubernetes patch versions follow the `patch` channel; add maintenance windows for predictable timing.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `VM size of AgentPoolProfile ... is not allowed` / `SkuNotAvailable` | Size not offered in the region/zone | `az vm list-skus -l eastus --resource-type virtualMachines -o table`; pick another size or region |
| `InsufficientSubnetSize` / `SubnetIsFull` | Subnet too small for nodes + surge | Use a bigger subnet (the default /20 is plenty with overlay) |
| `ServiceCidrOverlapExistingSubnetsCidr` | `service_cidr` or `pod_cidr` overlaps the VNet | Choose ranges outside the VNet address space |
| `LinkedAuthorizationFailed ... subnets/join/action` | Control-plane identity lacks subnet rights (propagation) | Re-run apply after a minute (the role is created first) |
| `kubectl`: `Forbidden ... User "..." cannot list resource` | No Azure RBAC Kubernetes role for your identity | Keep `grant_deployer_cluster_admin = true` or add yourself to `cluster_admin_principal_ids`; wait 1–2 min |
| `kubelogin is not installed` | Missing kubelogin | `az aks install-cli` |
| `OperationNotAllowed ... quota` / `Standard BasV2 Family vCPUs` | Regional or family vCPU quota | Request quota for the VM family (BasV2 for the default size) |
| `InvalidParameter` on the system pool VM size | System pools need at least 2 vCPU and 4 GiB (e.g. B2ats_v2 has only 1 GiB) | Keep `Standard_B2als_v2` or larger |
