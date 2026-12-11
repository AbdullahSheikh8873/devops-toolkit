# Azure — Linux VM Scale Set (`compute/vmss`)

A Linux VM Scale Set in Uniform or Flexible orchestration, with CPU-based autoscale, a health-gated rolling upgrade policy, automatic OS image upgrades (Uniform) and an optional load balancer backend pool.

## What this creates

- **Scale set** `vmss-<project>-<env>-<name>` (`Standard_B2ats_v2`, Ubuntu 24.04 LTS Gen2), selected by `orchestration_mode`:
  - `Uniform` (default): `azurerm_linux_virtual_machine_scale_set`, system-assigned identity, Trusted Launch, optional LB `health_probe_id`
  - `Flexible`: `azurerm_orchestrated_virtual_machine_scale_set`, user-assigned identities only, standard VM APIs per instance
- SSH key login only, encrypted OS disks, managed boot diagnostics, cloud-init nginx demo (`enable_nginx_demo`).
- NIC settings use the **azurerm 5.x names** `accelerated_networking_enabled` / `ip_forwarding_enabled`.
- **Application Health extension** (`ApplicationHealthLinux`) probing `health_check` (HTTP 80 `/` by default): the health signal for rolling upgrades, OS upgrades and (optional) automatic instance repair.
- **Upgrade policy**: `upgrade_mode = "Rolling"` with batches of 20 % and health gates; **automatic OS image upgrades** with automatic rollback (`automatic_os_upgrade_enabled` / `automatic_rollback_enabled`, Uniform only).
- **Autoscale setting** `autoscale-<project>-<env>-<name>`: 1–3 instances, +1 above 70 % average CPU (5 min), −1 below 30 % (10 min), optional e-mail notifications.
- Optional **load balancer backend pools** (`load_balancer_backend_address_pool_ids`) and NIC-level NSG.

## Architecture

```mermaid
flowchart LR
  lb[Load balancer<br/>optional] -.-> vmss
  subgraph vmss[vmss-acme-dev-web]
    i1[instance] --- i2[instance] --- i3[...]
  end
  hx[Application Health<br/>extension] -->|healthy?| vmss
  as[Autoscale<br/>CPU 30-70 %] -->|1..3| vmss
  img[(Ubuntu 24.04<br/>latest image)] -. rolling OS upgrade .-> vmss
  vmss --- snet[snet-app]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- An SSH key pair: `ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519`.
- Permissions: **Virtual Machine Contributor**, **Monitoring Contributor** (autoscale) and subnet join rights (or Contributor).
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Compute`**, **`Microsoft.Network`** and **`Microsoft.Insights`** (autoscale). Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Compute
  az provider register --namespace Microsoft.Network
  az provider register --namespace Microsoft.Insights
  ```

- Apply first: `foundation/vnet`, `foundation/nsg`. Optional: `networking/load-balancer` (backend pool), `foundation/rbac-identity`.
- Instances need outbound internet for the nginx install, otherwise the health check stays unhealthy: NAT Gateway on the subnet (`foundation/vnet`) or a load balancer outbound rule.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `admin_ssh_public_key` | SSH public key for admin_username (the file content, e.g. $(cat ~/.ssh/id_ed25519.pub)). Password login is disabled. | `string` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `subnet_id` | Subnet for the instances. From foundation/vnet: terraform output -json subnet_ids \| jq -r .app | `string` | n/a | yes |
| `admin_username` | Linux admin user name (SSH key login only). | `string` | `"azureuser"` | no |
| `autoscale` | CPU-based autoscale: add one instance above scale_out_cpu % (average over evaluation_window), remove one below scale_in_cpu %. | `object({ minimum = optional(number, 1) default = optional(number, 1) maximum = optional(number, 3) scale_out_cpu = optional(number, 70) scale_in_cpu = optional(number, 30) notification_emails = optional(list(string), []) scale_out_cooldown = optional(string, "PT5M") scale_in_cooldown = optional(string, "PT10M") evaluation_window = optional(string, "PT5M") scale_in_eval_window = optional(string, "PT10M") })` | `{}` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `custom_data` | Your own cloud-init / shell script (plain text). Overrides enable_nginx_demo. Make sure the health check still gets an answer. | `string` | `null` | no |
| `enable_automatic_instance_repair` | Replace instances that report unhealthy for longer than the grace period. Off by default so a broken demo app does not cause a repair loop. | `bool` | `false` | no |
| `enable_automatic_os_upgrade` | Uniform only: roll out new OS image versions automatically, health-gated, with automatic rollback. | `bool` | `true` | no |
| `enable_nginx_demo` | Install nginx with a demo page through cloud-init (the default health check probes it). Needs outbound internet: NAT Gateway, public IPs or a load balancer outbound rule. | `bool` | `true` | no |
| `encryption_at_host_enabled` | Encrypt temp disks and caches on the host. Needs: az feature register --namespace Microsoft.Compute --name EncryptionAtHost | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `health_check` | Application Health extension settings. Rolling upgrades, automatic OS upgrades and instance repair use this signal. | `object({ protocol = optional(string, "http") port = optional(number, 80) request_path = optional(string, "/") })` | `{}` | no |
| `health_probe_id` | Load balancer health probe for rolling upgrades (Uniform only). Null = the Application Health extension decides instance health. | `string` | `null` | no |
| `load_balancer_backend_address_pool_ids` | Load balancer backend pools to join (e.g. from networking/load-balancer). Empty = no load balancer. | `list(string)` | `[]` | no |
| `location` | Azure region of the scale set (must match the subnet's VNet region). | `string` | `"eastus"` | no |
| `name` | Role of the scale set, used in its name: vmss-&lt;project&gt;-&lt;environment&gt;-&lt;name&gt;. | `string` | `"web"` | no |
| `network_security_group_id` | Optional NSG on the instances' NICs (subnet NSGs from foundation/nsg apply anyway). | `string` | `null` | no |
| `orchestration_mode` | Uniform (identical instances, automatic OS upgrades, LB probe support) or Flexible (mix VM sizes, standard VM APIs, Microsoft's recommended mode for new workloads). | `string` | `"Uniform"` | no |
| `os_disk_storage_account_type` | OS disk type of every instance. | `string` | `"Standard_LRS"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-vmss". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Microsoft.Insights is needed for the autoscale setting. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Compute", "Microsoft.Network", "Microsoft.Insights"]` | no |
| `rolling_upgrade` | Rolling upgrade policy (used when upgrade_mode = Rolling). pause_time_between_batches is an ISO 8601 duration. | `object({ max_batch_instance_percent = optional(number, 20) max_unhealthy_instance_percent = optional(number, 20) max_unhealthy_upgraded_instance_percent = optional(number, 20) pause_time_between_batches = optional(string, "PT0S") })` | `{}` | no |
| `source_image` | Marketplace image. Keep version = "latest" for automatic OS image upgrades. Default: Ubuntu Server 24.04 LTS (Gen2). | `object({ publisher = string offer = string sku = string version = string })` | `{ publisher = "Canonical" offer = "ubuntu-24_04-lts" sku = "server" version = "latest" }` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `upgrade_mode` | How model changes reach instances: Rolling (batches, health-gated), Automatic (all at once) or Manual. | `string` | `"Rolling"` | no |
| `user_assigned_identity_ids` | User-assigned managed identities for the instances. Uniform also always gets a system-assigned identity; Flexible supports user-assigned identities only. | `list(string)` | `[]` | no |
| `vm_size` | Instance size. Standard_B2ats_v2 (2 vCPU, 1 GiB, B-series v2) is the cheapest general-purpose size and replaces the retiring Standard_B1s. | `string` | `"Standard_B2ats_v2"` | no |
| `zones` | Availability zones to spread instances over, e.g. ["1", "2", "3"]. Empty = regional (no zones). | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
|------|-------------|
| `autoscale_setting_id` | Resource ID of the autoscale setting. |
| `list_instances_command` | List the instances with their private IPs. |
| `orchestration_mode` | Orchestration mode in use. |
| `principal_id` | Object ID of the system-assigned identity (Uniform only; null for Flexible, which uses user_assigned_identity_ids). |
| `resource_group_name` | Resource group of the scale set. |
| `vmss_id` | Resource ID of the scale set (Uniform or Flexible). |
| `vmss_name` | Name of the scale set. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/compute/vmss
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, subnet_id, admin_ssh_public_key
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the inputs:

```bash
cd ../../foundation/vnet && terraform output -json subnet_ids | jq -r .app
cd ../../networking/load-balancer && terraform output -raw backend_address_pool_id   # optional
```

Watch it work:

```bash
$(terraform output -raw list_instances_command)
az vmss get-instance-view -g <rg> -n <vmss name> --query "virtualMachine.statusesSummary"
az vmss rolling-upgrade get-latest -g <rg> -n <vmss name>    # after a model change
```

Terraform ignores `instances` after creation, so autoscale owns the instance count.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| `Standard_B2ats_v2` × 1 instance (730 h) | on | ≈ $6.86 per instance |
| OS disk Standard HDD S4 per instance | on | $1.54 per instance |
| Autoscale setting, health extension | on | $0 |
| Scaled out to the maximum (3 instances) | — | ≈ $25.20 |
| **Total (defaults, 1 instance)** | | **≈ $8.40** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- Instances and their OS disks are deleted with the scale set. Remove the scale set from any load balancer rules managed elsewhere first if destroy reports the pool is in use.

## Security notes

- SSH keys only, no public IPs on instances; reach them through Azure Bastion or put them behind a load balancer.
- Automatic OS image upgrades keep the base image patched with health-gated batches and automatic rollback.
- Uniform instances get Trusted Launch (Secure Boot + vTPM). Disks are always encrypted at rest; enable `encryption_at_host_enabled` after the feature registration for host-level encryption.
- Give instances access to secrets through a managed identity (data-plane RBAC), never through `custom_data`.
- Turn on `enable_automatic_instance_repair` once the app's health endpoint is reliable.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `Rolling Upgrade mode is not supported for this Virtual Machine Scale Set because a health probe or health extension was not provided` | No health signal | Keep the Application Health extension (default) or pass `health_probe_id` |
| Rolling upgrade stuck / `exceeded max unhealthy instance percent` | Health check fails (nginx not installed, wrong port/path) | Fix outbound internet or `health_check`; check `az vmss get-instance-view` |
| `Automatic OS Upgrade is not supported` | Image version pinned, or Flexible mode | Use `version = "latest"`; Flexible does not support this policy here |
| `OperationNotAllowed ... cores quota` / `Standard BasV2 Family vCPUs` | Regional or family vCPU quota (each B2ats_v2 instance uses 2 vCPUs, so 3 instances need 6) | Lower `autoscale.maximum` or request quota for the BasV2 family |
| `SkuNotAvailable` | Size not available in region / zone | Pick another size, zone or region |
| Autoscale never scales | Metric threshold not reached, or cooldown | Load the instances (`stress`), check the autoscale run history in the portal |
