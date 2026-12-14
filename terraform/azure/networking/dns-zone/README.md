# Azure — DNS zones (`networking/dns-zone`)

A public Azure DNS zone with A, CNAME and TXT record sets from map variables, and an optional private DNS zone linked to one or more VNets.

## What this creates

- **Public DNS zone** `zone_name` (e.g. `dev.acme.com`), hosted on four Azure name servers (output `name_servers`).
- **Record sets** from maps keyed by relative name (`@` = apex):
  - `a_records`: fixed IPv4 addresses **or** an alias (`target_resource_id`) to an Azure public IP / Front Door, which follows IP changes automatically
  - `cname_records`: e.g. `www` → a Front Door endpoint (the apex cannot be a CNAME; validation stops it)
  - `txt_records`: SPF, domain-verification tokens, ...
- Optional **private DNS zone** `private_zone_name`, **VNet links** from `private_zone_vnet_links` (optional VM auto-registration) and private **A / CNAME** records.
  - azurerm 5.x: the private records and the VNet link use **`private_dns_zone_id`** (`zone_name` / `private_dns_zone_name` / `resource_group_name` were removed from them). Public record sets still use `zone_name` + `resource_group_name`.

## Architecture

```mermaid
flowchart LR
  reg[Registrar / parent zone<br/>NS delegation] --> zone[dev.acme.com<br/>Azure DNS public zone]
  zone --> a[app A -> AGW public IP]
  zone --> cname[www CNAME -> Front Door]
  zone --> txt["@ TXT (SPF / verification)"]
  pz[internal.acme.com<br/>private zone] -. VNet link .-> vnet[vnet-acme-dev]
  vm[VMs in the VNet] -->|168.63.129.16| pz
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **DNS Zone Contributor** + **Private DNS Zone Contributor** (or Contributor) on the resource group, and **Network Contributor** on the VNets you link.
- A domain you control, so you can set the NS records at the registrar (or in the parent zone).
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Network`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Network
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`); `foundation/vnet` for private zone links.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `zone_name` | Public DNS zone, e.g. acme.com or dev.acme.com. Delegate it at your registrar (or parent zone) to the name_servers output. | `string` | n/a | yes |
| `a_records` | A record sets keyed by relative name ("@" = zone apex, "www", ...). records: IPv4 addresses, e.g. the public IP of networking/application-gateway. target_resource_id: alias to an Azure public IP / Front Door instead of fixed IPs. | `map(object({ records = optional(list(string), []) target_resource_id = optional(string) ttl = optional(number, 300) }))` | `{}` | no |
| `cname_records` | CNAME record sets keyed by relative name (not "@": the apex cannot be a CNAME), e.g. { www = { record = "fde-acme-dev-abc123.z01.azurefd.net" } }. | `map(object({ record = string ttl = optional(number, 300) }))` | `{}` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `location` | Azure region of the resource group. DNS zones themselves are global. | `string` | `"eastus"` | no |
| `private_a_records` | A records in the private zone keyed by relative name, e.g. { db = { records = ["10.20.2.10"] } }. | `map(object({ records = list(string) ttl = optional(number, 300) }))` | `{}` | no |
| `private_cname_records` | CNAME records in the private zone keyed by relative name. | `map(object({ record = string ttl = optional(number, 300) }))` | `{}` | no |
| `private_zone_name` | Optional private DNS zone, e.g. internal.acme.com or a Private Link zone such as privatelink.blob.core.windows.net. Null = none. | `string` | `null` | no |
| `private_zone_vnet_links` | VNets that resolve the private zone, keyed by label (from foundation/vnet: terraform output -raw vnet_id). registration_enabled = true auto-registers VM host names (one registration zone per VNet). | `map(object({ virtual_network_id = string registration_enabled = optional(bool, false) }))` | `{}` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-dns". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Network"]` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `txt_records` | TXT record sets keyed by relative name, e.g. { "@" = { values = ["v=spf1 -all"] } } or domain verification tokens. | `map(object({ values = list(string) ttl = optional(number, 3600) }))` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `dns_zone_id` | Public DNS zone ID (input dns_zone_id for networking/front-door): terraform output -raw dns_zone_id |
| `dns_zone_name` | Public DNS zone name. |
| `name_servers` | Azure name servers of the public zone: set them as NS records at your registrar (or parent zone) to delegate the domain. |
| `private_dns_zone_id` | Private DNS zone ID (e.g. for private endpoint DNS zone groups), null without a private zone. |
| `private_dns_zone_name` | Private DNS zone name. |
| `record_fqdns` | FQDNs of the public A, CNAME and TXT records keyed by type and name. |
| `resource_group_name` | Resource group of the DNS zones. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/networking/dns-zone
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, zone_name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan

terraform output -json name_servers   # set these as NS records at your registrar
dig +short NS dev.acme.com            # check the delegation (can take up to 48 h, usually minutes)
```

Record targets from other folders:

```bash
cd ../application-gateway && terraform output -raw public_ip_address   # a_records
cd ../front-door && terraform output -raw endpoint_host_name           # cname_records
cd ../../foundation/vnet && terraform output -raw vnet_id              # private_zone_vnet_links
cd ../../networking/dns-zone && terraform output -raw dns_zone_id      # dns_zone_id for networking/front-door
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Public zone (first 25 zones) | on | $0.50 |
| Public DNS queries (first 1 billion) | on | $0.40 per million |
| Private zone | off | $0.25 |
| Private DNS queries | off | $0.40 per million |
| **Total (defaults)** | | **≈ $0.50 + queries** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- Remove the NS delegation at the registrar / parent zone first, so the domain is not left delegated to name servers you no longer control.
- Records created by other folders in this zone (e.g. `networking/front-door` with `dns_zone_id`) must be destroyed there first, or the zone deletion fails.

## Security notes

- Every record lives in code: review DNS changes like any other change, because a wrong record redirects users.
- **Dangling DNS** (a CNAME/A to a deleted Azure resource) enables subdomain takeover. Prefer alias A records (`target_resource_id`), which disappear with their target, and delete records together with their targets.
- Consider a `CanNotDelete` lock on the production zone (`foundation/resource-group` lock on its resource group).
- Private zones resolve only inside linked VNets; turn `registration_enabled` on for at most one zone per VNet.
- An `"@" TXT "v=spf1 -all"` record tells mail receivers this domain sends no mail (anti-spoofing); change it if the domain does send mail.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Records do not resolve publicly | NS delegation missing at the registrar | Copy `name_servers` to the registrar; check with `dig NS <zone>` |
| `CNAME record ... conflicts with other records` | A CNAME cannot coexist with other records of the same name | Use one record type per name, or an alias A record |
| Validation error on `cname_records["@"]` | Apex CNAMEs are not allowed by DNS | Use an alias A record (`target_resource_id`) |
| `ResourceGroupNotFound` / zone in use on destroy | Other folders still manage records in the zone | Destroy those records first |
| `Conflict ... virtual network is already linked with registration` | A VNet can auto-register into only one private zone | Set `registration_enabled = false` on the extra link |
