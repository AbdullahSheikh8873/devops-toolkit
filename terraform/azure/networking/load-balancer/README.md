# Azure — Standard Load Balancer (`networking/load-balancer`)

A Standard SKU Layer-4 load balancer: public by default (static public IP), or internal when you give it a subnet. One backend pool, an HTTP health probe, load-balancing rules from a map, an outbound rule for internet egress and an optional inbound NAT rule for SSH.

## What this creates

- **Public IP** `pip-<project>-<env>-lb` (Standard, static, optional zones and DNS label) — public mode only.
- **Load balancer** `lbe-<project>-<env>` (public) or `lbi-<project>-<env>` (internal, `frontend_subnet_id` set), Standard SKU.
- **Backend pool** `bepool-web`. Members join from:
  - `compute/vmss` (`load_balancer_backend_address_pool_ids = [backend_address_pool_id]`), or
  - existing VM NICs listed in `backend_nic_ip_configurations` (`compute/virtual-machine` → `network_interface_id`).
- **Health probe** (`Http` on port 80 path `/` by default; `Https` or `Tcp` possible).
- **Load-balancing rules** from `lb_rules` (default: TCP 80 → 80), with **`floating_ip_enabled = false`** and **`tcp_reset_enabled = true`** (the azurerm 5.x names; `enable_floating_ip` / `enable_tcp_reset` were removed).
- **Outbound rule** (public mode, `enable_outbound_rule = true`): backends in private subnets reach the internet through the load balancer's IP (SNAT, 1024 ports each); inbound rules use `disable_outbound_snat`.
- Optional **inbound NAT rule for SSH** (`enable_ssh_nat_rule`, off): frontend ports `50000-50009` map to port 22 of each pool member.

## Architecture

```mermaid
flowchart LR
  client((Internet)) -->|TCP 80| pip[pip-acme-dev-lb<br/>static, Standard]
  pip --> lb[lbe-acme-dev<br/>rule-http + probe]
  lb --> pool[bepool-web]
  pool --> vm1[VM / VMSS instance]
  pool --> vm2[VM / VMSS instance]
  vm1 -. outbound rule SNAT .-> pip
  admin[Admin IP] -. "optional NAT 50000+ -> 22" .-> lb
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Network Contributor** (or Contributor) on the resource group, plus on the backend NICs' resource group when you use `backend_nic_ip_configurations`.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Network`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Network
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`), `foundation/vnet` + `foundation/nsg` (the backends' subnet NSG must allow the rule ports from `Internet` and the probe from `AzureLoadBalancer`). Backends come from `compute/vmss` or `compute/virtual-machine`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `backend_nic_ip_configurations` | Existing VM NICs to add to the backend pool, keyed by any label (compute/virtual-machine: terraform output -raw network_interface_id). VM scale sets join through their own load_balancer_backend_address_pool_ids input instead. | `map(object({ network_interface_id = string ip_configuration_name = optional(string, "ipconfig1") }))` | `{}` | no |
| `backend_pool_name` | Suffix of the backend pool name (bepool-&lt;name&gt;). | `string` | `"web"` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `domain_name_label` | Optional DNS label of the public IP: &lt;label&gt;.&lt;location&gt;.cloudapp.azure.com. Null = none. | `string` | `null` | no |
| `enable_outbound_rule` | Public load balancer only: outbound rule so backends in private subnets can reach the internet through the load balancer's public IP (SNAT). | `bool` | `true` | no |
| `enable_ssh_nat_rule` | Inbound NAT rule for SSH: frontend ports ssh_nat_frontend_port_start.. map to port 22 of each backend. The subnet NSG must still allow 22 from ssh_allowed_cidrs (foundation/nsg). Prefer Azure Bastion. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `frontend_private_ip_address` | Static private frontend IP for an internal load balancer. Null = dynamic. Ignored for a public load balancer. | `string` | `null` | no |
| `frontend_subnet_id` | Null = public load balancer with a Standard static public IP. A subnet ID (from foundation/vnet: terraform output -json subnet_ids \| jq -r .app) = internal load balancer in that subnet. | `string` | `null` | no |
| `health_probe` | Health probe of the backend pool. protocol Http/Https checks request_path for a 200; Tcp only checks that the port accepts connections. | `object({ protocol = optional(string, "Http") port = optional(number, 80) request_path = optional(string, "/") interval_in_seconds = optional(number, 5) probe_threshold = optional(number, 1) })` | `{}` | no |
| `lb_rules` | Load-balancing rules keyed by name (rule-&lt;key&gt;). All rules use the backend pool and the health probe. load_distribution: Default (5-tuple hash), SourceIP or SourceIPProtocol (session persistence). | `map(object({ frontend_port = number backend_port = number protocol = optional(string, "Tcp") idle_timeout_in_minutes = optional(number, 4) load_distribution = optional(string, "Default") }))` | `{ http = { frontend_port = 80 backend_port = 80 } }` | no |
| `location` | Azure region of the load balancer and its public IP. | `string` | `"eastus"` | no |
| `outbound_allocated_ports` | SNAT ports per backend instance for the outbound rule (multiple of 8). 1024 supports up to 63 instances per frontend IP. | `number` | `1024` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-lb". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Network"]` | no |
| `ssh_nat_frontend_port_start` | First frontend port of the SSH NAT rule; backend N gets port start + N. | `number` | `50000` | no |
| `ssh_nat_max_backends` | Number of frontend ports reserved for the SSH NAT rule (one per backend instance). | `number` | `10` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `zones` | Availability zones of the frontend (public IP or private frontend). ["1", "2", "3"] = zone-redundant at no extra cost in regions with zones. Empty = no zone. | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
|------|-------------|
| `backend_address_pool_id` | Backend pool ID. Input load_balancer_backend_address_pool_ids for compute/vmss: terraform output -raw backend_address_pool_id |
| `frontend_fqdn` | FQDN of the public IP when domain_name_label is set, otherwise null. |
| `frontend_ip_address` | Frontend IP: the static public IP (public load balancer) or the private IP (internal load balancer). |
| `health_probe_id` | Health probe ID. Input health_probe_id for rolling upgrades in compute/vmss (Uniform). |
| `load_balancer_id` | Resource ID of the load balancer. |
| `load_balancer_name` | Name of the load balancer. |
| `resource_group_name` | Resource group of the load balancer. |
| `ssh_nat_frontend_ports` | Frontend port range of the SSH NAT rule (backend N = start + N), or null when enable_ssh_nat_rule = false. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/networking/load-balancer
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan

curl -s "http://$(terraform output -raw frontend_ip_address)/"
```

Dependencies and hand-offs:

```bash
cd ../../foundation/resource-group && terraform output -json resource_group_names | jq -r .network   # resource_group_name
cd ../vnet && terraform output -json subnet_ids | jq -r .app        # frontend_subnet_id (internal LB only)
cd ../../compute/virtual-machine && terraform output -raw network_interface_id   # backend_nic_ip_configurations
cd ../../networking/load-balancer
terraform output -raw backend_address_pool_id   # load_balancer_backend_address_pool_ids in compute/vmss
terraform output -raw health_probe_id           # health_probe_id in compute/vmss (Uniform, rolling upgrades)
```

SSH through the NAT rule (when enabled): `ssh -p 50000 azureuser@$(terraform output -raw frontend_ip_address)` reaches the first pool member.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Standard Load Balancer, first 5 rules (LB + outbound + NAT rules) | on | ~$18.25 |
| Each additional rule | — | ~$7.30 |
| Data processed | on | $0.005 / GB |
| Standard static public IP | on (public mode) | ~$3.65 |
| **Total (defaults)** | | **≈ $22 + data** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroy (or detach) the backends' references first if they live in other folders: `compute/vmss` keeps the pool ID in its network profile, so remove it there (`load_balancer_backend_address_pool_ids = []`) and apply before destroying this folder, or destroy `compute/vmss` first.

## Security notes

- A load balancer has no firewall of its own: the **NSG on the backend subnet** (`foundation/nsg`) decides who gets in. Allow only the rule ports from `Internet` and keep the deny-all default.
- Only 80/443 should be exposed publicly (CONVENTIONS.md 2.8). For HTTPS termination, WAF or path routing use `networking/application-gateway` or `networking/front-door` instead.
- The SSH NAT rule is off by default. If you enable it, the subnet NSG must allow port 22 only from `ssh_allowed_cidrs` (never `0.0.0.0/0`); Azure Bastion (`networking/bastion`) is the better option.
- Outbound rule SNAT uses the same public IP as inbound traffic, so external allow-lists can trust one address.
- For production: `zones = ["1", "2", "3"]`, two or more backends, and consider DDoS Network Protection.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Backends never become healthy | NSG blocks the probe, or nothing listens on the probe path | Allow `AzureLoadBalancer` inbound in the NSG; check `curl localhost/` on the VM |
| `LoadBalancingRuleMustDisableSNATSinceSameFrontendIPConfigurationIsReferencedByOutboundRule` | Inbound rule and outbound rule share a frontend without `disable_outbound_snat` | Handled automatically; keep `enable_outbound_rule` and the rules in this folder |
| `CannotAddResourcesWithDifferentSkusToBackendPool` / Basic SKU errors | Basic public IP or Basic LB resources on the NICs | Use Standard SKU public IPs on the VMs, or none |
| VMs have no internet after removing the outbound rule | Subnets are private (no default outbound access) | Keep `enable_outbound_rule = true` or use the NAT Gateway in `foundation/vnet` |
| `InUseBackendAddressPoolCannotBeDeleted` on destroy | A VMSS or NIC still references the pool | Remove the pool from `compute/vmss` / destroy it first |
| `PrivateIPAddressNotInSubnet` | `frontend_private_ip_address` outside `frontend_subnet_id` | Pick a free IP inside the subnet range |
