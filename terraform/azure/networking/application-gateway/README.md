# Azure — Application Gateway v2 (`networking/application-gateway`)

A Layer-7 load balancer (Standard_v2, or WAF_v2 with a WAF policy) in the dedicated `AppGatewaySubnet`, with autoscaling, an HTTP listener, an optional HTTPS listener whose certificate comes from Key Vault, one backend pool, backend settings and a health probe.

> **Cost warning:** an Application Gateway v2 bills a fixed hourly charge whether or not it serves traffic: about **$180/month** for Standard_v2 and **$323/month** for WAF_v2 before capacity units. Destroy it when you are done practicing.

## What this creates

- **Public IP** `pip-<project>-<env>-agw` (Standard, static, optional zones / DNS label).
- **Application Gateway** `agw-<project>-<env>`:
  - SKU `Standard_v2`, or `WAF_v2` when `enable_waf = true`
  - **autoscale** `autoscale_min_capacity` (0) to `autoscale_max_capacity` (2)
  - **`http2_enabled = true`** (azurerm 5.x name; `enable_http2` was removed)
  - TLS policy `AppGwSslPolicy20220101S` (TLS 1.2+, strong ciphers only)
  - **HTTP listener** on 80 → backend pool; with HTTPS enabled it becomes a **301 redirect to HTTPS**
  - optional **HTTPS listener** on 443 with a certificate referenced from **Key Vault** (`https_certificate_key_vault_secret_id`)
  - **backend pool** of FQDNs and/or IPs, backend HTTP settings, and a **health probe** (`/`, 200–399)
- **WAF policy** `waf-<project>-<env>-agw` (WAF_v2 only): Microsoft Default Rule Set 2.1 + Bot Manager 1.1, Prevention mode, request body inspection.
- **User-assigned identity** `id-<project>-<env>-agw` + **Key Vault Secrets User** on `key_vault_id` (HTTPS only), so the gateway can read the certificate.

## Architecture

```mermaid
flowchart LR
  client((Internet)) -->|80 / 443| pip[pip-acme-dev-agw]
  pip --> agw[agw-acme-dev<br/>Standard_v2 / WAF_v2<br/>AppGatewaySubnet]
  waf[WAF policy<br/>DRS 2.1 + Bot Manager] -. optional .-> agw
  kv[(Key Vault<br/>TLS certificate)] -. "id-acme-dev-agw<br/>Key Vault Secrets User" .-> agw
  agw -->|probe + route| pool[bepool-web]
  pool --> vm[VMs / internal LB]
  pool --> app[App Service]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Network Contributor** (or Contributor) on the resource group and the VNet; for HTTPS also **User Access Administrator** (or Owner) on the Key Vault to create the role assignment.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Network`** and **`Microsoft.ManagedIdentity`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Network
  az provider register --namespace Microsoft.ManagedIdentity
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`) and `foundation/vnet` (the `AppGatewaySubnet`, a /24 used by nothing else). If an NSG is attached to that subnet it must allow `GatewayManager` on 65200-65535 and `AzureLoadBalancer`. For HTTPS: `security/key-vault` with the certificate imported.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `subnet_id` | Dedicated Application Gateway subnet, /24 recommended (from foundation/vnet: terraform output -json subnet_ids \| jq -r .AppGatewaySubnet). | `string` | n/a | yes |
| `autoscale_max_capacity` | Maximum capacity units (caps the bill under load). | `number` | `2` | no |
| `autoscale_min_capacity` | Minimum capacity units. 0 is the cheapest (you still pay the fixed gateway hours); 2+ avoids cold scale-out for production. | `number` | `0` | no |
| `backend_fqdns` | Backend host names, e.g. an App Service default host name (compute/app-service: app-acme-dev.azurewebsites.net). | `list(string)` | `[]` | no |
| `backend_ip_addresses` | Backend IP addresses, e.g. VM private IPs (compute/virtual-machine: terraform output -raw private_ip) or an internal load balancer. | `list(string)` | `[]` | no |
| `backend_name` | Short name of the backend, used in pool / settings / probe names. | `string` | `"web"` | no |
| `backend_port` | Backend port (80 for Http, 443 for Https backends). | `number` | `80` | no |
| `backend_protocol` | Protocol from the gateway to the backends (and of the health probe). Use Https for App Service backends. | `string` | `"Http"` | no |
| `backend_request_timeout` | Seconds the gateway waits for a backend response. | `number` | `30` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `domain_name_label` | Optional DNS label of the public IP: &lt;label&gt;.&lt;location&gt;.cloudapp.azure.com. Null = none. | `string` | `null` | no |
| `enable_waf` | WAF_v2 tier with a WAF policy (Microsoft Default Rule Set 2.1 + Bot Manager). False = Standard_v2. WAF_v2 costs ~80% more. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `health_probe_path` | Path the health probe requests; 200-399 counts as healthy. | `string` | `"/"` | no |
| `https_certificate_key_vault_secret_id` | Versionless Key Vault secret ID of a PFX certificate (az keyvault certificate show --query sid, without the version). Set = HTTPS listener on 443 and HTTP 80 redirects to it. Null = HTTP only. | `string` | `null` | no |
| `key_vault_id` | Key Vault holding the certificate (from security/key-vault: terraform output -raw key_vault_id). The gateway identity gets Key Vault Secrets User on it. Null = grant the role yourself. | `string` | `null` | no |
| `listener_host_names` | Host names the listeners answer for (multi-site). Empty = basic listeners that accept any host. | `list(string)` | `[]` | no |
| `location` | Azure region of the Application Gateway (same region as its VNet). | `string` | `"eastus"` | no |
| `pick_host_name_from_backend_address` | Send the backend FQDN as Host header (required for App Service / multi-tenant backends). False for VMs and IP backends. | `bool` | `false` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-agw". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Network", "Microsoft.ManagedIdentity"]` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `waf_mode` | WAF policy mode: Prevention blocks matches, Detection only logs them (use it first to tune false positives). | `string` | `"Prevention"` | no |
| `zones` | Availability zones of the gateway and its public IP. ["1", "2", "3"] = zone-redundant (no extra charge for v2). Empty = no zone. | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
|------|-------------|
| `application_gateway_id` | Resource ID of the Application Gateway (target for diagnostic settings in monitoring/log-analytics-monitor). |
| `application_gateway_name` | Name of the Application Gateway. |
| `backend_address_pool_id` | Backend pool ID (VMSS can join it through application_gateway_backend_address_pool_ids). |
| `identity_principal_id` | Principal ID of the gateway's user-assigned identity (HTTPS only); grant it Key Vault Secrets User if key_vault_id was null. |
| `public_fqdn` | FQDN of the public IP when domain_name_label is set, otherwise null. |
| `public_ip_address` | Public IP of the gateway: point your DNS A record here (networking/dns-zone). |
| `resource_group_name` | Resource group of the Application Gateway. |
| `waf_policy_id` | WAF policy ID (null unless enable_waf = true). |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/networking/application-gateway
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, subnet_id, backends
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan                          # takes ~5-10 minutes

curl -sI "http://$(terraform output -raw public_ip_address)/"
```

Dependencies:

```bash
cd ../../foundation/vnet && terraform output -json subnet_ids | jq -r .AppGatewaySubnet   # subnet_id
cd ../../compute/virtual-machine && terraform output -raw private_ip                     # backend_ip_addresses
cd ../../security/key-vault && terraform output -raw key_vault_id                       # key_vault_id
```

HTTPS with a certificate in Key Vault:

```bash
az keyvault certificate import --vault-name <kv> -n www-acme-com -f www.acme.com.pfx
az keyvault certificate show --vault-name <kv> -n www-acme-com --query sid -o tsv   # drop the trailing /<version>
```

Use the versionless secret ID so the gateway picks up renewed certificates automatically (it polls every 4 hours).

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Standard_v2 fixed (730 h × $0.246) | on | ~$180 |
| Standard_v2 capacity unit (each, 730 h × $0.008) | autoscale | ~$5.84 |
| WAF_v2 fixed instead (730 h × $0.443) | off | ~$323 |
| WAF_v2 capacity unit (each, 730 h × $0.0144) | off | ~$10.51 |
| Standard static public IP | on | ~$3.65 |
| Data transfer out | on | from $0.087 / GB after the free 100 GB |
| **Total (defaults, light traffic)** | | **≈ $185–195** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy   # takes ~5-10 minutes
```

- Remove DNS records that point at the public IP (`networking/dns-zone`) so nothing dangles.
- The Key Vault certificate is not touched.

## Security notes

- Secure by default: TLS 1.2+ with strong ciphers only (`AppGwSslPolicy20220101S`), HTTP/2, and HTTP becomes a redirect as soon as a certificate is configured. The certificate never lands in Terraform state: only its Key Vault reference does.
- The default is **HTTP only** because a practice deployment has no certificate (checkov CKV_AZURE_217 is skipped for that reason). For anything real, set `https_certificate_key_vault_secret_id`.
- Turn on `enable_waf = true` for internet-facing production apps. Start with `waf_mode = "Detection"`, review the logs (`monitoring/log-analytics-monitor` diagnostic setting on `application_gateway_id`), then switch to `Prevention`.
- Lock the backends down so only the gateway can reach them: NSG rule from the `AppGatewaySubnet` prefix, or App Service access restrictions.
- For production: `zones = ["1", "2", "3"]`, `autoscale_min_capacity >= 2`, and diagnostic logs to Log Analytics.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `ApplicationGatewaySubnetCannotBeUsedByOtherResources` | Something else lives in the subnet | Use the dedicated `AppGatewaySubnet` from `foundation/vnet` |
| `ApplicationGatewayKeyVaultSecretException` / `Forbidden` reading the certificate | Role assignment missing or not propagated, or the vault firewall blocks the gateway | Set `key_vault_id` (or grant Key Vault Secrets User to `identity_principal_id`), wait a few minutes, allow trusted services / the subnet on the vault |
| 502 Bad Gateway | All backends unhealthy | `az network application-gateway show-backend-health -g <rg> -n <agw>`; check the probe path, NSG and `pick_host_name_from_backend_address` (needed for App Service) |
| `ApplicationGatewayInsufficientSubnetSize` | Subnet too small for max capacity | Use a /24 |
| NSG errors on the gateway subnet | Missing `GatewayManager` 65200-65535 inbound | Add that rule (and `AzureLoadBalancer`) to the subnet NSG |
| `ApplicationGatewayFirewallNotConfigured` | WAF_v2 without a policy | Keep `enable_waf` driving both SKU and policy (as here) |
