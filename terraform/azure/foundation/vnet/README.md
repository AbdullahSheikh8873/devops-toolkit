# Azure — Virtual network (`foundation/vnet`)

A virtual network with subnets from a map (app, data, AKS, Application Gateway, Bastion by default), service endpoints and delegations per subnet, and an optional NAT Gateway for explicit outbound internet access.

## What this creates

- **Virtual network** `vnet-<project>-<env>` with `address_space` (default `10.20.0.0/16`) and optional custom DNS servers.
- **Subnets** from `subnets` (separate `azurerm_subnet` resources):

  | Key | Name | Prefix | Notes |
  |---|---|---|---|
  | `app` | `snet-app` | 10.20.1.0/24 | VMs, VMSS, private endpoints |
  | `data` | `snet-data` | 10.20.2.0/24 | `Microsoft.Storage`, `Microsoft.KeyVault` service endpoints |
  | `aks` | `snet-aks` | 10.20.16.0/20 | AKS nodes (Azure CNI Overlay: pods use a separate CIDR) |
  | `AppGatewaySubnet` | `AppGatewaySubnet` | 10.20.3.0/24 | Application Gateway v2 (dedicated) |
  | `AzureBastionSubnet` | `AzureBastionSubnet` | 10.20.255.0/26 | Azure Bastion (exact name and /26 required) |

  - Service endpoints use the **`service_endpoint` block** (azurerm 5.x removed the `service_endpoints` list).
  - Optional **delegation** per subnet (e.g. `Microsoft.Web/serverFarms` for App Service VNet integration, `Microsoft.App/environments` for Container Apps).
  - Subnets are **private by default** (`default_outbound_access_enabled = false`): no implicit internet egress. Use the NAT Gateway, a public IP or a load balancer outbound rule.
- **NAT Gateway** `ng-<project>-<env>` + static public IP `pip-<project>-<env>-nat` (`enable_nat_gateway`, default off), attached to subnets with `nat_gateway = true` (`app`, `aks`).
- NSGs are **not** created here: `foundation/nsg` creates them and associates them with these subnets.

## Architecture

```mermaid
flowchart LR
  subgraph vnet[vnet-acme-dev 10.20.0.0/16]
    app[snet-app<br/>10.20.1.0/24]
    data[snet-data<br/>10.20.2.0/24<br/>service endpoints]
    aks[snet-aks<br/>10.20.16.0/20]
    agw[AppGatewaySubnet<br/>10.20.3.0/24]
    bas[AzureBastionSubnet<br/>10.20.255.0/26]
  end
  app -. optional .-> ng[NAT Gateway<br/>+ static PIP]
  aks -. optional .-> ng
  ng --> internet((Internet))
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Network Contributor** (or Contributor) on the resource group.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Network`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Network
  ```

- Apply first: `foundation/resource-group` (or set `create_resource_group = true`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `address_space` | Address space of the VNet. Must not overlap peered networks, on-premises ranges or the AKS service CIDR. | `list(string)` | `["10.20.0.0/16"]` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `dns_servers` | Custom DNS servers for the VNet. Empty = Azure-provided DNS. | `list(string)` | `[]` | no |
| `enable_nat_gateway` | Create a NAT Gateway with a static public IP and attach it to every subnet with nat_gateway = true (~$33/month + data). | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `location` | Azure region of the virtual network. | `string` | `"eastus"` | no |
| `nat_gateway_idle_timeout_in_minutes` | TCP idle timeout of the NAT Gateway in minutes. | `number` | `4` | no |
| `nat_gateway_zones` | Availability zone for the NAT Gateway and its public IP (one zone at most for a Standard NAT Gateway). Empty = no zone (regional). | `list(string)` | `[]` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-network". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Network"]` | no |
| `subnets` | Subnets keyed by role. name defaults to "snet-&lt;key&gt;", except reserved names (AzureBastionSubnet, GatewaySubnet, AzureFirewallSubnet, AppGatewaySubnet, ...) which are used as-is. service_endpoints become service_endpoint blocks (azurerm 5.x). nat_gateway = true attaches the NAT Gateway (when enable_nat_gateway = true). default_outbound_access_enabled = false makes the subnet private: VMs without a public IP, load balancer outbound rule or NAT Gateway have no internet access. | `map(object({ address_prefixes = list(string) name = optional(string) service_endpoints = optional(list(string), []) private_endpoint_network_policies = optional(string, "Enabled") default_outbound_access_enabled = optional(bool, false) nat_gateway = optional(bool, false) delegation = optional(object({ name = string service_name = string actions = optional(list(string)) })) }))` | `{ app = { address_prefixes = ["10.20.1.0/24"] nat_gateway = true } data = { address_prefixes = ["10.20.2.0/24"] service_endpoints = ["Microsoft.Storage", "Microsoft.KeyVault"] } aks = { address_prefixes = ["10.20.16.0/20"] nat_gateway = true } AppGatewaySubnet = { address_prefixes = ["10.20.3.0/24"] } AzureBastionSubnet = { address_prefixes = ["10.20.255.0/26"] } }` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `address_space` | Address space of the virtual network. |
| `nat_gateway_id` | NAT Gateway ID (null unless enable_nat_gateway = true). |
| `nat_gateway_public_ip` | Static outbound public IP of the NAT Gateway, e.g. for allow-lists on external services (null unless enable_nat_gateway = true). |
| `resource_group_name` | Resource group of the VNet. |
| `subnet_address_prefixes` | Subnet address prefixes keyed like var.subnets (e.g. source CIDRs for NSG rules). |
| `subnet_ids` | Subnet IDs keyed like var.subnets. Input subnet_id for compute folders and subnets for foundation/nsg: terraform output -json subnet_ids \| jq -r .app |
| `subnet_names` | Subnet names keyed like var.subnets. |
| `vnet_id` | Resource ID of the virtual network (input for private DNS zone links and peering). |
| `vnet_name` | Name of the virtual network. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/foundation/vnet
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the resource group from `foundation/resource-group`, and pass subnets on:

```bash
cd ../resource-group && terraform output -json resource_group_names | jq -r .network   # resource_group_name
cd ../vnet
terraform output -json subnet_ids                    # subnets map for foundation/nsg
terraform output -json subnet_ids | jq -r .app       # subnet_id for compute/virtual-machine, compute/vmss
terraform output -json subnet_ids | jq -r .aks       # vnet_subnet_id for compute/aks
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| VNet, subnets, service endpoints | on | $0 |
| NAT Gateway (730 h) + static Standard public IP | off | ~$32.85 + $3.65 |
| NAT Gateway data processed | off | $0.045 / GB |
| **Total (defaults)** | | **$0** |

Traffic between VNets (peering) and out to the internet is billed separately. Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

Destroy everything that uses the subnets first (VMs, AKS, Bastion, Application Gateway, private endpoints, `foundation/nsg`), then:

```bash
terraform destroy
```

- `InUseSubnetCannotBeDeleted` means something still has a NIC or a delegation in the subnet: find it with `az network vnet subnet show ... --query ipConfigurations`.

## Security notes

- Subnets are private by default: workloads only reach the internet through an explicit path (NAT Gateway, public IP, load balancer outbound rule). This matches Azure's retirement of default outbound access for new VNets.
- Associate an NSG with every workload subnet (`foundation/nsg`); Bastion and Application Gateway subnets need their own service-specific rules.
- `private_endpoint_network_policies = "Enabled"` makes NSGs and route tables apply to private endpoints too.
- Service endpoints keep traffic to Storage / Key Vault on the Azure backbone; combine them with the services' network rules (allow only these subnets). Prefer private endpoints for production data.
- For production also consider VNet flow logs (Network Watcher) and Azure DDoS Network Protection (expensive).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `NetcfgSubnetRangeOutsideVnet` | A subnet prefix is outside `address_space` | Adjust the prefix or extend `address_space` |
| `NetcfgSubnetRangesOverlap` | Two subnets overlap | Give every subnet its own range |
| `InUseSubnetCannotBeDeleted` | NICs, endpoints or a delegation still use the subnet | Destroy the dependent folders first |
| VMs cannot reach the internet (apt, pulls time out) | Subnet is private and there is no NAT / public IP | `enable_nat_gateway = true`, give the VM a public IP, or (practice only) `default_outbound_access_enabled = true` |
| `SubnetIsDelegated` / `SubnetMissingRequiredDelegation` | Service needs (or forbids) a delegation | Add or remove the `delegation` block for that subnet |
| `AzureBastionSubnet prefix must be at least /26` | Bastion subnet too small | Use a /26 or larger |
