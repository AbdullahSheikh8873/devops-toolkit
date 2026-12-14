# Azure — Front Door Standard (`networking/front-door`)

A global HTTPS entry point: Azure Front Door (Standard by default) with one endpoint, an origin group with health probes, one origin (any public HTTPS host name), a route that redirects HTTP to HTTPS, an optional custom domain with a free managed certificate, and an optional WAF policy.

## What this creates

- **Front Door profile** `afd-<project>-<env>` (`Standard_AzureFrontDoor`; `Premium_AzureFrontDoor` via `sku_name`).
- **Endpoint** `fde-<project>-<env>` → `https://fde-<project>-<env>-<hash>.z01.azurefd.net`.
- **Origin group** `og-web` (HTTPS `HEAD` health probe every 120 s, latency-based load balancing) and **origin** `origin-web` (`origin_host_name`, certificate name check on, host header = origin host name).
- **Route** `route-default`: `/*`, HTTP and HTTPS accepted, **HTTP redirects to HTTPS**, HTTPS-only to the origin, optional caching + compression (`enable_caching`).
- Optional **custom domain** (`custom_domain_host_name`) with a **Front Door managed certificate** and `tls.minimum_version = "TLS12"` (azurerm 5.x; `minimum_tls_version` was removed), associated with the route. With `dns_zone_id` this folder also creates the `_dnsauth` TXT validation record and the CNAME in Azure DNS.
- Optional **WAF policy** + security policy (`enable_waf`) on the endpoint and custom domain:
  - Standard: a per-IP **rate-limit** custom rule (managed rule sets are not available on Standard)
  - Premium: also **Microsoft Default Rule Set 2.1** and **Bot Manager 1.1**

## Architecture

```mermaid
flowchart LR
  user((Users)) -->|HTTPS| edge[Front Door edge<br/>afd-acme-dev / fde-acme-dev]
  dns[www.acme.com<br/>CNAME] -. optional .-> edge
  waf[WAF policy<br/>rate limit / DRS on Premium] -. optional .-> edge
  edge -->|route /* HTTPS only| og[og-web<br/>health probe]
  og --> origin[origin-web<br/>app-acme-dev.azurewebsites.net]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **CDN Profile Contributor** (or Contributor) on the resource group; **DNS Zone Contributor** on the zone when `dns_zone_id` is set.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Cdn`** (Azure DNS records use `Microsoft.Network`, already registered wherever the zone exists). Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Cdn
  ```

- An origin reachable over HTTPS with a valid public certificate, e.g. `compute/app-service`, `compute/container-apps` or a storage static website. Optional: `networking/dns-zone` for the custom domain.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `origin_host_name` | Public host name of the origin, served over HTTPS with a valid certificate, e.g. app-acme-dev.azurewebsites.net (compute/app-service), a Container App FQDN or a storage static website host. | `string` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `custom_domain_host_name` | Optional custom domain, e.g. www.acme.com, served with a free Front Door managed certificate (TLS 1.2 minimum). Null = only the azurefd.net host name. | `string` | `null` | no |
| `dns_zone_id` | Azure DNS zone of the custom domain (networking/dns-zone: terraform output -raw dns_zone_id). Set = this folder creates the _dnsauth TXT validation record and the CNAME. Null = create them at your DNS provider. | `string` | `null` | no |
| `enable_caching` | Cache responses at the edge (honours origin Cache-Control) and compress text content. Off = pure dynamic acceleration. | `bool` | `false` | no |
| `enable_waf` | Attach a WAF policy to the endpoint and custom domain. Standard: rate-limit custom rule only. Premium: plus Microsoft Default Rule Set 2.1 and Bot Manager. Policy ~$5/month + $1 per rule + requests. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `health_probe_interval_in_seconds` | Seconds between health probes from each Front Door edge (probes add origin traffic; keep it high for small origins). | `number` | `120` | no |
| `health_probe_path` | Path of the HTTPS HEAD health probe sent to the origin. | `string` | `"/"` | no |
| `location` | Azure region of the resource group. Front Door itself is global. | `string` | `"eastus"` | no |
| `origin_host_header` | Host header sent to the origin. Null = origin_host_name (required for App Service and other multi-tenant origins). | `string` | `null` | no |
| `origin_name` | Short name of the origin, used in origin and origin group names. | `string` | `"web"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-afd". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Cdn"]` | no |
| `response_timeout_seconds` | Seconds Front Door waits for the origin before returning 504. | `number` | `60` | no |
| `sku_name` | Front Door tier. Standard_AzureFrontDoor (~$35/month base) or Premium_AzureFrontDoor (~$330/month: managed WAF rule sets, bot protection, Private Link origins). | `string` | `"Standard_AzureFrontDoor"` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `waf_mode` | WAF mode: Prevention blocks, Detection only logs. | `string` | `"Prevention"` | no |
| `waf_rate_limit_per_minute` | Requests per minute from one client IP before the rate-limit rule blocks it. | `number` | `1000` | no |

## Outputs

| Name | Description |
|------|-------------|
| `custom_domain_validation_token` | Value for the _dnsauth.&lt;subdomain&gt; TXT record when the domain is hosted outside Azure DNS (null without a custom domain). |
| `endpoint_host_name` | Default host name of the endpoint (&lt;name&gt;-&lt;hash&gt;.z01.azurefd.net). CNAME target for custom domains. |
| `endpoint_url` | HTTPS URL of the default endpoint. |
| `firewall_policy_id` | Front Door WAF policy ID (null unless enable_waf = true). |
| `profile_id` | Resource ID of the Front Door profile (target for diagnostic settings). |
| `profile_resource_guid` | Front Door ID (X-Azure-FDID header). Lock the origin to this Front Door by checking the header, e.g. App Service access restriction with service tag AzureFrontDoor.Backend + this ID. |
| `resource_group_name` | Resource group of the Front Door profile. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/networking/front-door
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, origin_host_name
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan

curl -sI "$(terraform output -raw endpoint_url)"   # new endpoints can take ~5-10 minutes to propagate
```

Dependencies:

```bash
cd ../../compute/app-service && terraform output -raw url | sed 's#https://##'   # origin_host_name
cd ../../networking/dns-zone && terraform output -raw dns_zone_id                 # dns_zone_id (custom domain)
```

Custom domain hosted outside Azure DNS: create `_dnsauth.www` TXT = `terraform output -raw custom_domain_validation_token` and `www` CNAME = `terraform output -raw endpoint_host_name` at your DNS provider. Certificate issuance takes a few minutes after validation.

Lock the origin to this Front Door (App Service example): allow only service tag `AzureFrontDoor.Backend` with header `X-Azure-FDID = $(terraform output -raw profile_resource_guid)`.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Standard base fee | on | ~$35 |
| Requests (Standard, first 10 M per month, NA/EU) | on | ~$0.009 per 10 k |
| Data transfer edge → client (NA/EU) | on | from ~$0.083 / GB |
| Data transfer origin → edge | on | from ~$0.02 / GB |
| WAF policy on Standard (policy + 1 custom rule) | off | ~$6 + $0.60 per million requests |
| Premium base fee instead (managed WAF, Private Link) | off | ~$330 |
| **Total (defaults, light traffic)** | | **≈ $35–40** |

Prices are estimates (Front Door is billed per zone, eastus = zone 1). Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- If the custom domain's DNS records live at an external provider, delete the CNAME and `_dnsauth` TXT there too, so nothing points at a deleted endpoint (subdomain takeover risk).
- Front Door may take several minutes to release a custom domain; re-adding it to another profile right away can return `Conflict`.

## Security notes

- Secure by default: HTTPS everywhere (HTTP redirects, HTTPS-only to the origin with certificate name check), TLS 1.2 minimum on custom domains, managed certificates that renew automatically.
- Front Door does not hide the origin by itself. Restrict the origin to `AzureFrontDoor.Backend` plus the `X-Azure-FDID` header (above), or use Premium with Private Link origins.
- Enable the WAF for public apps. The Standard tier only supports custom rules (rate limit, geo, IP); the OWASP-style managed rule sets need `sku_name = "Premium_AzureFrontDoor"`.
- Delete DNS records before (or with) the profile to avoid dangling CNAMEs.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Endpoint returns 404 "Page not found" right after apply | Configuration still propagating to the edge | Wait 5–10 minutes |
| 502/503 from Front Door | Origin certificate does not match the host header, or origin unhealthy | Keep `origin_host_header` = the certificate's name; check `health_probe_path` |
| Custom domain stuck in `Pending` validation | TXT record missing or wrong | Create `_dnsauth.<subdomain>` with the current `custom_domain_validation_token` |
| `BadRequest: ... managed rule sets are only supported on Premium` | WAF managed rules on Standard | Handled: managed rules are only added on Premium |
| `The name ... is already in use` for the endpoint | Endpoint names are unique per profile and recently deleted names are held | Change `project` / `environment` or wait |
| Apex domain (`acme.com`) cannot use a CNAME | DNS forbids CNAME at the zone apex | Use `www.` here, or an Azure DNS alias A record for the apex |
