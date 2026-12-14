# Azure — Bastion (`networking/bastion`)

Azure Bastion: browser (and optionally native-client) SSH/RDP to VMs over TLS, without public IPs on the VMs and without opening port 22/3389 to the internet. SKU is a variable: Developer, Basic (default), Standard or Premium.

> **Cost warning:** Basic Bastion costs about **$140/month** while it exists, used or not. Destroy it after a practice session, or use the free **Developer** SKU where your region offers it.

## What this creates

- **Public IP** `pip-<project>-<env>-bas` (Standard, static) — not for Developer.
- **Bastion host** `bas-<project>-<env>` in the VNet's **`AzureBastionSubnet`** (`subnet_id`), SKU `sku`:

  | SKU | Created as | Highlights |
  |---|---|---|
  | `Developer` | shared service, `virtual_network_id`, no subnet / IP | free, 1 session, portal only, limited regions |
  | `Basic` (default) | dedicated, AzureBastionSubnet + public IP | portal SSH/RDP, 2 instances |
  | `Standard` | as Basic | **native client** (`az network bastion ssh`), file copy, IP connect, `scale_units` |
  | `Premium` | as Basic | Standard + session recording, private-only deployment |

- Clipboard copy/paste on (`copy_paste_enabled`), shareable links off. Standard-only options are set to `null` on the cheaper SKUs.

## Architecture

```mermaid
flowchart LR
  admin[Admin browser /<br/>az network bastion ssh] -->|HTTPS 443, Entra ID| pip[pip-acme-dev-bas]
  pip --> bas[bas-acme-dev<br/>AzureBastionSubnet]
  bas -->|SSH 22 / RDP 3389<br/>private IPs| vm1[vm-acme-dev-web01<br/>no public IP]
  bas --> vm2[VMSS instances]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Network Contributor** (or Contributor) on the resource group and the VNet. Users who connect need **Reader** on the VM, its NIC and the Bastion host.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Network`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Network
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`) and `foundation/vnet` with an `AzureBastionSubnet` of **/26 or larger** (the default VNet has one). Do **not** associate a generic deny-all NSG with that subnet; Bastion needs specific rules (443 from Internet, GatewayManager, 8080/5701 within the VNet, outbound 22/3389 to the VNet).
- Native client (Standard/Premium): Azure CLI with `az extension add --name bastion` and `az extension add --name ssh`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `copy_paste_enabled` | Allow clipboard copy/paste in browser sessions. Disable where data exfiltration is a concern. | `bool` | `true` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `file_copy_enabled` | Standard/Premium only: file upload/download through native RDP clients. | `bool` | `false` | no |
| `ip_connect_enabled` | Standard/Premium only: connect to any private IP (peered or on-premises), not just Azure VMs. | `bool` | `false` | no |
| `location` | Azure region of Azure Bastion (same region as its VNet). | `string` | `"eastus"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-bastion". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Network"]` | no |
| `scale_units` | Standard/Premium only: instances (2 = ~40 concurrent RDP / 80 SSH sessions). Each unit above 2 adds cost. | `number` | `2` | no |
| `sku` | Bastion SKU. Developer: free, 1 session, portal only, limited regions. Basic (~$140/month): dedicated, portal SSH/RDP. Standard (~$212/month + scale units): native client (az network bastion ssh), file copy, IP connect, scaling. Premium adds session recording. | `string` | `"Basic"` | no |
| `subnet_id` | AzureBastionSubnet (/26 or larger) of the VNet (from foundation/vnet: terraform output -json subnet_ids \| jq -r .AzureBastionSubnet). Required for Basic, Standard and Premium; ignored for Developer. | `string` | `null` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `tunneling_enabled` | Standard/Premium only: native client support (az network bastion ssh / rdp / tunnel). | `bool` | `true` | no |
| `virtual_network_id` | VNet to reach with the Developer SKU (from foundation/vnet: terraform output -raw vnet_id). Ignored for other SKUs. | `string` | `null` | no |
| `zones` | Availability zones of Bastion and its public IP (Basic and higher, in regions with zones). Empty = no zone. | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
|------|-------------|
| `bastion_id` | Resource ID of Azure Bastion. |
| `bastion_name` | Name of Azure Bastion (for az network bastion ssh --name). |
| `dns_name` | Bastion host DNS name. |
| `public_ip_address` | Public IP of Bastion (null for the Developer SKU). |
| `resource_group_name` | Resource group of Azure Bastion. |
| `ssh_command_example` | Native-client SSH through Bastion (Standard/Premium with tunneling_enabled); replace &lt;vm_id&gt; with compute/virtual-machine: terraform output -raw vm_id. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/networking/bastion
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, subnet_id
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan                          # takes ~5-10 minutes
```

Dependencies:

```bash
cd ../../foundation/vnet
terraform output -json subnet_ids | jq -r .AzureBastionSubnet   # subnet_id
terraform output -raw vnet_id                                   # virtual_network_id (Developer SKU)
```

Connect:

- **Portal** (any SKU): VM → *Connect* → *Bastion* → SSH with your private key.
- **Native client** (`sku = "Standard"`, `tunneling_enabled = true`):

  ```bash
  VM_ID=$(cd ../../compute/virtual-machine && terraform output -raw vm_id)
  az network bastion ssh --name "$(terraform output -raw bastion_name)" \
    --resource-group "$(terraform output -raw resource_group_name)" \
    --target-resource-id "$VM_ID" --auth-type ssh-key --username azureuser --ssh-key ~/.ssh/id_ed25519
  ```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Developer SKU | off | $0 |
| Basic (730 h × $0.19) | on | ~$139 |
| Standard (730 h × $0.29), 2 scale units included | off | ~$212 |
| Each extra Standard scale unit (730 h × $0.14) | off | ~$102 |
| Premium (730 h × $0.45) | off | ~$329 |
| Standard static public IP | on | ~$3.65 |
| Outbound data | on | first 5 GB free, then ~$0.087 / GB |
| **Total (defaults)** | | **≈ $143** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy   # takes ~5-10 minutes
```

The `AzureBastionSubnet` stays in `foundation/vnet` and can be reused.

## Security notes

- Secure by default: VMs need no public IP and no inbound SSH/RDP from the internet; sessions run over TLS 443 through the Azure portal or Entra ID-authenticated CLI. This is the recommended alternative to `ssh_allowed_cidrs` rules (CONVENTIONS.md 2.8).
- Grant **Reader** on Bastion/VM/NIC only to people who need access, and keep SSH key (or Entra ID) authentication on the VMs.
- Shareable links are disabled (they allow access without an Azure login). Disable `copy_paste_enabled` / `file_copy_enabled` where data exfiltration matters.
- For production: Standard or Premium with `zones = ["1", "2", "3"]`, diagnostic logs (`BastionAuditLogs`) to Log Analytics via `monitoring/log-analytics-monitor`, and session recording on Premium.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `AzureBastionSubnet prefix must be at least /26` | Subnet too small | Use a /26 or larger in `foundation/vnet` |
| `NetworkSecurityGroupNotCompliantForAzureBastionSubnet` | NSG on the subnet lacks Bastion's required rules | Remove the NSG or add the documented Bastion rules |
| `BastionHostSkuNotAvailable` / Developer SKU not supported | Developer is only offered in some regions | Use `sku = "Basic"` or a supported region |
| `az network bastion ssh`: "native client not enabled" | Basic SKU or `tunneling_enabled = false` | `sku = "Standard"` and `tunneling_enabled = true` |
| Portal connect hangs | VM NSG blocks 22/3389 from the Bastion subnet | Allow 22/3389 from `VirtualNetwork` (or the Bastion subnet prefix) on the VM subnet NSG |
| `Scale units can only be set on Standard` | Changed SKU without resetting features | Handled: Standard-only options are null on other SKUs |
