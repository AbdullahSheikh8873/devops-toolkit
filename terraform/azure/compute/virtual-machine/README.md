# Azure — Linux virtual machine (`compute/virtual-machine`)

A single Ubuntu 24.04 LTS VM with secure defaults: SSH key login only, Trusted Launch, encrypted managed disk, system-assigned managed identity, managed boot diagnostics and a demo nginx page from cloud-init.

## What this creates

- **Linux VM** `vm-<project>-<env>-<vm_name>` (`Standard_B2ats_v2` default: 2 vCPU, 1 GiB, B-series v2) from Canonical **Ubuntu Server 24.04 LTS** (Gen2, `ubuntu-24_04-lts` / `server`, latest).
  - `disable_password_authentication = true`, one SSH key (`admin_ssh_public_key`)
  - **Trusted Launch** (Secure Boot + vTPM)
  - OS disk: `Standard_LRS` 30 GiB, always encrypted at rest (platform-managed keys, or `disk_encryption_set_id` for customer-managed keys); optional **encryption at host**
  - **system-assigned managed identity** (+ optional user-assigned identities)
  - **boot diagnostics** with managed storage (serial console works, no storage account needed)
  - periodic patch assessment (Azure Update Manager)
  - **cloud-init** (`templates/cloud-init.yaml.tftpl`) installing nginx with a demo page (`enable_nginx_demo`), or your own `custom_data`
- **NIC** `nic-<project>-<env>-<vm_name>` in `subnet_id`, optional NIC-level NSG association.
- Optional static Standard **public IP** `pip-<project>-<env>-<vm_name>` (`enable_public_ip`, default off).

## Architecture

```mermaid
flowchart LR
  you((You)) -->|SSH key, via Bastion or public IP| vm[vm-acme-dev-web01<br/>Ubuntu 24.04, B2ats_v2]
  vm --- nic[NIC] --- snet[snet-app<br/>+ NSG]
  pip[Public IP<br/>optional] -.-> nic
  vm --- disk[(OS disk<br/>encrypted)]
  vm --- mi[System-assigned<br/>managed identity]
  ci[cloud-init<br/>nginx demo] -.-> vm
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- An SSH key pair: `ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519`.
- Permissions: **Virtual Machine Contributor** + **Network Contributor** (or Contributor) on the resource group, and `Microsoft.Network/virtualNetworks/subnets/join/action` on the subnet.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Compute`** and **`Microsoft.Network`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Compute
  az provider register --namespace Microsoft.Network
  ```

- Apply first: `foundation/vnet` (subnet) and `foundation/nsg` (subnet NSG). Optional: `foundation/rbac-identity`, `networking/bastion`.
- The VM needs outbound internet for the nginx install: `enable_public_ip = true`, or a NAT Gateway on the subnet (`enable_nat_gateway` in `foundation/vnet`). Subnets from `foundation/vnet` are private by default.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `admin_ssh_public_key` | SSH public key for admin_username (the file content, e.g. $(cat ~/.ssh/id_ed25519.pub)). Password login is disabled. | `string` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `subnet_id` | Subnet for the VM's NIC. From foundation/vnet: terraform output -json subnet_ids \| jq -r .app | `string` | n/a | yes |
| `admin_username` | Linux admin user name (SSH key login only). | `string` | `"azureuser"` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `custom_data` | Your own cloud-init / shell script (plain text, base64-encoded by Terraform). Overrides enable_nginx_demo. Changing it replaces the VM. | `string` | `null` | no |
| `disk_encryption_set_id` | Disk Encryption Set ID for customer-managed keys. Null = platform-managed keys (disks are always encrypted at rest). | `string` | `null` | no |
| `enable_nginx_demo` | Install nginx with a demo page through cloud-init. Needs outbound internet (public IP or NAT Gateway) for the package download. | `bool` | `true` | no |
| `enable_public_ip` | Give the VM a static Standard public IP (~$3.65/month). Off = private only: reach it through Azure Bastion, a VPN or a load balancer. | `bool` | `false` | no |
| `encryption_at_host_enabled` | Encrypt temp disk and disk caches on the host too. Needs a one-time feature registration: az feature register --namespace Microsoft.Compute --name EncryptionAtHost | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `location` | Azure region of the VM (must match the subnet's VNet region). | `string` | `"eastus"` | no |
| `network_security_group_id` | Optional NSG to associate with the NIC (subnet-level NSGs from foundation/nsg apply anyway): terraform output -json nsg_ids \| jq -r .web | `string` | `null` | no |
| `os_disk_size_gb` | OS disk size in GiB (the Ubuntu image needs at least 30). | `number` | `30` | no |
| `os_disk_storage_account_type` | OS disk type. Standard_LRS (HDD) is the cheapest; StandardSSD_LRS or Premium_LRS for real workloads. | `string` | `"Standard_LRS"` | no |
| `patch_mode` | Guest OS patching: ImageDefault (unattended-upgrades in the image) or AutomaticByPlatform (Azure-orchestrated). | `string` | `"ImageDefault"` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-vm". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Compute", "Microsoft.Network"]` | no |
| `source_image` | Marketplace image. Default: Canonical Ubuntu Server 24.04 LTS (Gen2). List others with: az vm image list --publisher Canonical --all -o table | `object({ publisher = string offer = string sku = string version = string })` | `{ publisher = "Canonical" offer = "ubuntu-24_04-lts" sku = "server" version = "latest" }` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `trusted_launch_enabled` | Secure Boot + vTPM (Trusted Launch). Needs a Gen2 image and a size that supports it (B2ats_v2 and the default Ubuntu image do). | `bool` | `true` | no |
| `user_assigned_identity_ids` | User-assigned managed identities to attach in addition to the system-assigned one (e.g. from foundation/rbac-identity: terraform output -raw identity_id). | `list(string)` | `[]` | no |
| `vm_name` | Role of the VM, used in its name: vm-&lt;project&gt;-&lt;environment&gt;-&lt;vm_name&gt;. | `string` | `"web01"` | no |
| `vm_size` | VM size. Standard_B2ats_v2 (2 vCPU, 1 GiB, B-series v2) is the cheapest general-purpose size and replaces the retiring Standard_B1s. | `string` | `"Standard_B2ats_v2"` | no |
| `zone` | Availability zone ("1", "2" or "3"). Null = no zone. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `bastion_ssh_command` | SSH through Azure Bastion (Standard SKU with native client support) without a public IP on the VM. |
| `network_interface_id` | NIC ID (e.g. to add the VM to a load balancer backend pool). |
| `principal_id` | Object ID of the VM's system-assigned managed identity, for role assignments (e.g. Key Vault Secrets User). |
| `private_ip` | Private IP address of the VM. |
| `public_ip` | Static public IP of the VM (null unless enable_public_ip = true). |
| `resource_group_name` | Resource group of the VM. |
| `ssh_command` | SSH command (public IP when enabled, otherwise the private IP: run it from inside the VNet or through Bastion). |
| `vm_id` | Resource ID of the virtual machine. |
| `vm_name` | Name of the virtual machine. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/compute/virtual-machine
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, subnet_id, admin_ssh_public_key
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the inputs from the other folders:

```bash
cd ../../foundation/resource-group && terraform output -json resource_group_names | jq -r .app
cd ../vnet && terraform output -json subnet_ids | jq -r .app
cd ../nsg  && terraform output -json nsg_ids | jq -r .web          # optional NIC-level NSG
cat ~/.ssh/id_ed25519.pub                                         # admin_ssh_public_key
```

Connect and check nginx (cloud-init needs 1–3 minutes after boot):

```bash
$(terraform output -raw ssh_command)
cloud-init status --wait && curl -s localhost     # on the VM
curl -s http://$(terraform output -raw public_ip) # from your laptop, if public IP + NSG allow 80
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| `Standard_B2ats_v2` Linux, pay-as-you-go (730 h) | on | ≈ $6.86 (750 h/month free for 12 months on new accounts) |
| OS disk Standard HDD S4 (32 GiB) | on | $1.54 |
| Static Standard public IP | off | $3.65 |
| `StandardSSD_LRS` E4 instead of HDD | — | $2.40 |
| `Standard_B2als_v2` (2 vCPU, 4 GiB) if 1 GiB is too little | — | ≈ $27.45 |
| **Total (defaults)** | | **≈ $8.40** |

Stop the VM with `az vm deallocate` to stop compute charges (the disk is still billed). Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- The OS disk is deleted with the VM. Take a snapshot first if you need the data: `az snapshot create -g <rg> -n snap-web01 --source <os disk id>`.

## Security notes

- Password login is disabled; SSH keys only. Prefer **Azure Bastion** over a public IP, and keep port 22 limited to `ssh_allowed_cidrs` in `foundation/nsg`.
- Trusted Launch protects against boot kits; disks are always encrypted at rest. For stricter compliance turn on `encryption_at_host_enabled` (after the feature registration) and pass a `disk_encryption_set_id` (customer-managed key).
- Grant the managed identity data-plane roles (e.g. Key Vault Secrets User) instead of putting secrets in cloud-init: `custom_data` is visible to anyone who can read the VM model.
- The demo page is plain HTTP. In production put VMs behind an Application Gateway / Load Balancer with TLS and no public IP.
- Consider `patch_mode = "AutomaticByPlatform"` for Azure-orchestrated guest patching.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| tflint notice `retired or announced-for-retirement Virtual Machine Size` | `vm_size` set to a B-series v1 size (B1s, B2s, ...), which Azure is retiring | Use a B-series v2 size such as `Standard_B2ats_v2` (the default) or `Standard_B2als_v2` |
| `SkuNotAvailable` / `The requested size ... is not available` | Size not offered in the region or zone | `az vm list-skus -l eastus --size Standard_B2 -o table`, pick another size, zone or region |
| `OperationNotAllowed ... Standard BasV2 Family vCPUs` | Family vCPU quota is 0 or too low (common on new and trial subscriptions) | Request quota for the BasV2 family in the portal (Subscriptions → Usage + quotas), or use another region |
| `MissingSubscriptionRegistration ... Microsoft.Compute` | Resource Provider not registered | `az provider register --namespace Microsoft.Compute` |
| `InvalidParameter ... EncryptionAtHost` | Feature not registered | `az feature register --namespace Microsoft.Compute --name EncryptionAtHost`, wait for `Registered`, then `az provider register -n Microsoft.Compute` |
| `Trusted Launch is not supported for this VM size / image` | Gen1 image or unsupported size | Use a Gen2 image / supported size, or `trusted_launch_enabled = false` |
| nginx page never appears | No outbound internet (private subnet) | `enable_public_ip = true` or enable the NAT Gateway; check `/var/log/cloud-init-output.log` |
| `Permission denied (publickey)` | Wrong key or user | Use `admin_username` and the private key that matches `admin_ssh_public_key` |
| `OperationNotAllowed ... cores quota` | Regional vCPU quota reached | Request a quota increase or use a smaller size |
