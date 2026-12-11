# Azure — Network security groups (`foundation/nsg`)

Network security groups with a small set of safe built-in rules (web 80/443, SSH from your CIDRs only, VNet traffic, explicit deny-all), extra rules from variables, and subnet associations.

## What this creates

- **NSGs** `nsg-<project>-<env>-<key>` from `network_security_groups` (default: `web` and `app`).
- **Rules** as separate `azurerm_network_security_rule` resources:

  | Rule | Priority | Enabled by | What it allows |
  |---|---|---|---|
  | `AllowHttpHttpsInbound` | 100 | `allow_http_https_inbound` | TCP 80, 443 from `Internet` (public web tier) |
  | `AllowSshInbound` | 110 | `allow_ssh_inbound` | TCP 22 from `ssh_allowed_cidrs` (required, never `/0`) |
  | `AllowVnetInbound` | 120 | `allow_vnet_inbound` | Anything from `VirtualNetwork` |
  | custom `rules` | 200–4000 | `rules` map | Your own rules (CIDRs or service tags) |
  | `AllowAzureLoadBalancerInbound` | 4095 | `deny_all_inbound` (default on) | Load balancer health probes |
  | `DenyAllInbound` | 4096 | `deny_all_inbound` (default on) | Denies everything else, including Azure's default VNet-wide allow |

  Defaults: `web` = 80/443 from the internet + deny-all; `app` = SSH from `ssh_allowed_cidrs` + VNet traffic + deny-all.
- **Subnet associations** from each NSG's `subnet_ids` (subnet IDs from `foundation/vnet`). A subnet can have only one NSG.
- Validation rejects any custom inbound Allow rule from the internet (`*`, `0.0.0.0/0`, `Internet`, `Any`) on ports other than 80/443.

## Architecture

```mermaid
flowchart LR
  internet((Internet)) -->|80/443| web[nsg-acme-dev-web]
  admin((Admin CIDRs)) -->|22| app[nsg-acme-dev-app]
  web --> sw[snet-app]
  app --> sd[snet-data]
  lb[AzureLoadBalancer probes] -->|4095 allow| web
  deny[4096 DenyAllInbound] -.-> web
  deny -.-> app
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Network Contributor** on the NSG resource group and on the VNet (subnet association writes to the subnet).
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Network`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Network
  ```

- Apply first: `foundation/vnet` (subnet IDs).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `ssh_allowed_cidrs` | Source CIDRs allowed to reach port 22 in NSGs with allow_ssh_inbound = true (your office / VPN egress). Never 0.0.0.0/0. Prefer Azure Bastion. | `list(string)` | n/a | yes |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `location` | Azure region of the NSGs (must match the VNet region). | `string` | `"eastus"` | no |
| `network_security_groups` | NSGs keyed by role (name: nsg-&lt;project&gt;-&lt;environment&gt;-&lt;key&gt;). subnet_ids: subnets to associate, keyed by any label (from foundation/vnet: terraform output -json subnet_ids). Built-in rules: allow_http_https_inbound (80/443 from Internet, priority 100), allow_ssh_inbound (22 from ssh_allowed_cidrs, 110), allow_vnet_inbound (all from VirtualNetwork, 120), deny_all_inbound (allow the Azure load balancer probe at 4095, deny everything else at 4096). rules: extra rules with priorities 200-4000; source and destination prefixes accept CIDRs or service tags. | `map(object({ subnet_ids = optional(map(string), {}) allow_http_https_inbound = optional(bool, false) allow_ssh_inbound = optional(bool, false) allow_vnet_inbound = optional(bool, false) deny_all_inbound = optional(bool, true) rules = optional(map(object({ priority = number direction = optional(string, "Inbound") access = optional(string, "Allow") protocol = optional(string, "Tcp") source_address_prefixes = list(string) source_port_range = optional(string, "*") destination_address_prefix = optional(string, "*") destination_port_ranges = list(string) description = optional(string) })), {}) }))` | `{ web = { allow_http_https_inbound = true } app = { allow_ssh_inbound = true allow_vnet_inbound = true } }` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), usually the VNet's group from foundation/resource-group. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-nsg". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Network"]` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `nsg_ids` | NSG IDs keyed like var.network_security_groups (input network_security_group_id for NIC-level association in compute folders). |
| `nsg_names` | NSG names keyed like var.network_security_groups. |
| `resource_group_name` | Resource group of the NSGs. |
| `rules` | Effective rules per NSG: "&lt;nsg&gt;.&lt;rule&gt;" =&gt; priority, direction, access and ports. |
| `subnet_associations` | Subnet-to-NSG associations created, keyed "&lt;nsg&gt;.&lt;subnet label&gt;". |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/foundation/nsg
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, ssh_allowed_cidrs, subnet_ids
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the inputs:

```bash
curl -s https://ifconfig.me                                  # your public IP -> ssh_allowed_cidrs = ["<ip>/32"]
cd ../vnet && terraform output -json subnet_ids               # subnet IDs for subnet_ids
cd ../vnet && terraform output -json subnet_address_prefixes  # CIDRs for custom rules
```

Check the effective rules on a VM NIC after apply:

```bash
az network nic list-effective-nsg -g <rg> -n <nic name>
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| NSGs, rules, associations | on | $0 |
| **Total (defaults)** | | **$0** |

NSG flow logs / VNet flow logs (not created here) are billed per GB. Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroying removes the associations first, so the subnets are left without an NSG (traffic falls back to Azure's default rules). Destroy or re-protect the workloads in those subnets first.

## Security notes

- `DenyAllInbound` (4096) overrides Azure's default `AllowVnetInBound` (65000), so east-west traffic is blocked unless you allow it (`allow_vnet_inbound` or a specific rule). Prefer specific subnet-to-subnet rules over `allow_vnet_inbound` in production.
- SSH is only ever open to `ssh_allowed_cidrs`. Better: no SSH rule at all and **Azure Bastion** (`networking/bastion`) or Entra ID SSH login.
- Port 80 is only for an HTTP→HTTPS redirect on a public web tier; terminate TLS on an Application Gateway / Front Door in production and keep the VMs private.
- Do not associate these NSGs with `AzureBastionSubnet` or `AppGatewaySubnet`: those subnets need service-specific rules (e.g. `GatewayManager` 65200-65535 for Application Gateway v2).
- Outbound traffic is not restricted (Azure default allows internet egress where a path exists). Add Outbound Deny rules or an Azure Firewall for strict egress control.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `SecurityRuleConflict` / `duplicate priority` | Two rules in one NSG share a priority and direction | Use unique priorities (custom: 200–4000) |
| Validation: `Inbound Allow rules from the internet ... only allowed on ports 80 and 443` | Custom rule opens another port to the internet | Use a specific CIDR or service tag as source |
| `AnotherOperationInProgress` on association | Subnet is being updated by another operation | Re-run apply |
| Load balancer health probes fail | Probe traffic blocked | Keep `deny_all_inbound = true` (it adds the AzureLoadBalancer allow) or add your own probe rule |
| App tier cannot reach the data tier | `DenyAllInbound` blocks east-west traffic | Add a rule from the app subnet CIDR, or `allow_vnet_inbound = true` |
| `NetworkSecurityGroupNotCompliantForAzureBastionSubnet` | NSG associated with the Bastion subnet | Remove that association |
