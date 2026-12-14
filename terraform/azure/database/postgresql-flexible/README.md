# Azure — PostgreSQL Flexible Server (`database/postgresql-flexible`)

Azure Database for PostgreSQL Flexible Server (Burstable B1ms by default) with a version variable, either a public endpoint behind firewall rules or private VNet integration, a generated admin password stored in Key Vault, Entra ID authentication, 7-day backups and an optional zone-redundant HA standby.

## What this creates

- **Flexible server** `psql-<project>-<env>-<random>`:
  - `postgresql_version` (17), `sku_name` `B_Standard_B1ms` (1 vCore, 2 GiB), 32 GiB storage with auto-grow
  - **password + Entra ID authentication**; admin `psqladmin` with a **generated 32-char password**, written to **Key Vault** (`key_vault_id`) and never output; optional **Entra admin** (`entra_admin_object_id`)
  - backups kept **7 days** (`backup_retention_days`), optional geo-redundant backups
  - optional **zone-redundant HA** (`enable_high_availability`, General Purpose / Memory Optimized only)
  - maintenance window Sunday 02:00 (server time)
- **Network** (`network_mode`, fixed at creation):
  - `public` (default): public endpoint, **firewall rules** from `firewall_rules` (empty = no access), optional "Allow Azure services" rule (off)
  - `private`: **VNet integration** in a subnet delegated to `Microsoft.DBforPostgreSQL/flexibleServers`, no public endpoint, plus a private DNS zone `<server>.private.postgres.database.azure.com` linked to the VNet (or bring your own `private_dns_zone_id`)
- **Server parameters**: `require_secure_transport = on`, `ssl_min_protocol_version = TLSv1.2`, connection/disconnection/checkpoint logging, connection throttling.
- **Databases** from `databases` (default `appdb`, UTF8).
- Optional CanNotDelete lock on the server.

## Architecture

```mermaid
flowchart LR
  subgraph public[network_mode = public]
    dev[Engineer IP] -->|5432, TLS 1.2| fw{firewall rules}
  end
  subgraph private[network_mode = private]
    app[App in VNet] -->|private IP| dz[private DNS zone]
  end
  fw --> psql[(psql-acme-dev-xxxx<br/>B_Standard_B1ms<br/>backups 7 d)]
  dz --> psql
  psql -. optional HA .-> standby[(standby<br/>other zone)]
  tf[Terraform] -->|generated password| kv[(Key Vault)]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Contributor** on the resource group (and **Network Contributor** on the VNet in private mode); **Key Vault Secrets Officer** on the vault.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.DBforPostgreSQL`** and **`Microsoft.Network`** (private DNS zone in private mode). Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.DBforPostgreSQL
  az provider register --namespace Microsoft.Network
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`), `security/key-vault` (recommended). Private mode: a subnet in `foundation/vnet` delegated to `Microsoft.DBforPostgreSQL/flexibleServers`, for example:

  ```hcl
  psql = {
    address_prefixes = ["10.20.5.0/28"]
    delegation = {
      name         = "postgres"
      service_name = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions      = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
  ```

- `psql` client to connect.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `administrator_login` | Admin login for password authentication. Its generated password goes to Key Vault (key_vault_id). | `string` | `"psqladmin"` | no |
| `allow_azure_services` | Public mode: add the 0.0.0.0 rule that lets every Azure service (any tenant) connect. Prefer private mode. | `bool` | `false` | no |
| `backup_retention_days` | Point-in-time restore window in days. | `number` | `7` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `databases` | Databases to create (UTF8, en_US.utf8). | `list(string)` | `["appdb"]` | no |
| `delegated_subnet_id` | Private mode: empty subnet delegated to Microsoft.DBforPostgreSQL/flexibleServers (foundation/vnet subnet with that delegation). | `string` | `null` | no |
| `enable_delete_lock` | Put a CanNotDelete management lock on the server. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `enable_high_availability` | Zone-redundant HA with a hot standby in another zone (doubles compute and storage cost). Not available on Burstable SKUs. | `bool` | `false` | no |
| `entra_admin_name` | Display name (UPN for users) of the Entra admin; it becomes the PostgreSQL role name. | `string` | `null` | no |
| `entra_admin_object_id` | Object ID of an Entra ID admin (user, group or service principal). Null = no Entra admin (password auth only until you add one). | `string` | `null` | no |
| `entra_admin_principal_type` | Type of the Entra admin: User, Group or ServicePrincipal. | `string` | `"Group"` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `firewall_rules` | Public mode: firewall rules keyed by name, e.g. { office = { start_ip_address = "203.0.113.10", end_ip_address = "203.0.113.10" } }. Empty = nobody from the internet. | `map(object({ start_ip_address = string end_ip_address = string }))` | `{}` | no |
| `geo_redundant_backup_enabled` | Copy backups to the paired region for geo-restore (doubles backup storage cost; cannot be changed after creation). | `bool` | `false` | no |
| `key_vault_id` | Key Vault that stores the generated admin password (security/key-vault: terraform output -raw key_vault_id). The caller needs Key Vault Secrets Officer on it. Null = the password only lives in Terraform state. | `string` | `null` | no |
| `location` | Azure region of the PostgreSQL Flexible Server. | `string` | `"eastus"` | no |
| `network_mode` | public: public endpoint limited by firewall_rules. private: VNet integration in a delegated subnet, no public endpoint (cannot be changed after creation). | `string` | `"public"` | no |
| `postgresql_version` | PostgreSQL major version. Major upgrades are in-place but one-way: test them on a copy first. | `string` | `"17"` | no |
| `private_dns_zone_id` | Private mode: existing private DNS zone ending in .postgres.database.azure.com, already linked to the VNet. Null = create &lt;server&gt;.private.postgres.database.azure.com. | `string` | `null` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-psql". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.DBforPostgreSQL", "Microsoft.Network"]` | no |
| `server_configurations` | Server parameters (name =&gt; value). Defaults enforce TLS 1.2+ and log connections for auditing. | `map(string)` | `{ require_secure_transport = "on" ssl_min_protocol_version = "TLSv1.2" log_connections = "on" log_disconnections = "on" log_checkpoints = "on" "connection_throttle.enable" = "on" }` | no |
| `sku_name` | Compute SKU: B_Standard_B1ms (Burstable, 1 vCore / 2 GiB, the cheapest), GP_Standard_D2ds_v5 (General Purpose), MO_Standard_E2ds_v5 (Memory Optimized). | `string` | `"B_Standard_B1ms"` | no |
| `standby_availability_zone` | Zone of the HA standby. Null = Azure picks one. | `string` | `null` | no |
| `storage_mb` | Storage size in MiB (32768 = 32 GiB, the minimum). Auto-grow is on; storage can grow but never shrink. | `number` | `32768` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `virtual_network_id` | Private mode: VNet to link the private DNS zone to (foundation/vnet: terraform output -raw vnet_id). Not needed when private_dns_zone_id is given. | `string` | `null` | no |
| `zone` | Availability zone of the primary server. Null = Azure picks one. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `admin_password_secret_id` | Versionless Key Vault secret ID of the admin password (null without key_vault_id). |
| `administrator_login` | Admin login (the password is in Key Vault, see admin_password_secret_id). |
| `database_names` | Databases created on the server. |
| `psql_command` | psql connection example (the password comes from Key Vault through PGPASSWORD). |
| `resource_group_name` | Resource group of the PostgreSQL server. |
| `server_fqdn` | Host name for connections (&lt;name&gt;.postgres.database.azure.com; resolves to a private IP in private mode). |
| `server_id` | Resource ID of the flexible server (target for diagnostic settings and metric alerts). |
| `server_name` | Name of the flexible server. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/database/postgresql-flexible
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, key_vault_id, firewall_rules
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan                          # ~5-10 minutes

export PGPASSWORD=$(az keyvault secret show --id "$(terraform output -raw admin_password_secret_id)" --query value -o tsv)
eval "$(terraform output -raw psql_command)" -c "select version();"
```

Dependencies:

```bash
cd ../../security/key-vault && terraform output -raw key_vault_id                 # key_vault_id
cd ../../foundation/vnet && terraform output -json subnet_ids | jq -r .psql       # delegated_subnet_id (private mode)
terraform output -raw vnet_id                                                     # virtual_network_id (private mode)
```

Entra ID login (after setting an Entra admin): `export PGPASSWORD=$(az account get-access-token --resource-type oss-rdbms --query accessToken -o tsv)` and connect with `user=<entra_admin_name>`.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Burstable B_Standard_B1ms compute (730 h) | on | ~$12.41 |
| Storage 32 GiB (P4) | on | ~$3.68 |
| Backup storage up to 100% of provisioned storage | on | $0 |
| General Purpose D2ds_v5 instead | off | ~$125 |
| Zone-redundant HA | off | doubles compute + storage |
| Geo-redundant backup | off | ~$0.20 / GiB of backups |
| **Total (defaults)** | | **≈ $16** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage. Stop a dev server when idle (`az postgres flexible-server stop`; compute is not billed while stopped, it restarts automatically after 7 days).

## Destroy

```bash
terraform destroy
```

- With `enable_delete_lock = true`, set it to `false` and apply first.
- Deleted servers can be restored for 7 days from the portal ("Restore a dropped server"); after that the backups are gone.
- The Key Vault secret is soft-deleted with the vault's retention.

## Security notes

- Secure by default: TLS 1.2+ enforced (`require_secure_transport`, `ssl_min_protocol_version`), no internet access until you add a firewall rule, no "Allow Azure services" rule, generated password in Key Vault, encryption at rest with service-managed keys, connection logging.
- Prefer **private mode** for real workloads (no public endpoint at all; checkov CKV2_AZURE_57 skipped for the public default) and Entra ID logins with managed identities over the password.
- The password is also in Terraform state: keep state in the `00-backend` account (Entra-only access).
- For production: a GP SKU with `enable_high_availability = true`, `geo_redundant_backup_enabled = true` (checkov CKV_AZURE_136), longer `backup_retention_days`, `enable_delete_lock = true`, an Entra admin group, and diagnostic logs (`PostgreSQLLogs`) to Log Analytics.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `connection ... timed out` | IP not in `firewall_rules` (public) or client outside the VNet (private) | Add your IP; for private mode connect from the VNet (VM via Bastion) |
| `no pg_hba.conf entry ... SSL off` | Client does not use TLS | Add `sslmode=require` |
| `ServerNameAlreadyExists` | Names are global | The random suffix avoids this; re-run apply |
| `SubnetMissingRequiredDelegation` / `SubnetIsNotEmpty` | Private mode subnet not delegated or shared | Use an empty subnet delegated to `Microsoft.DBforPostgreSQL/flexibleServers` |
| `Private DNS zone name must end with postgres.database.azure.com` | Wrong `private_dns_zone_id` | Leave it null (created here) or use a zone with that suffix |
| `HA is not supported for Burstable` | `enable_high_availability` with a B_ SKU | Validation stops it; pick a GP_ / MO_ SKU |
| `InvalidParameterValue ... ssl_min_protocol_version` | Unsupported parameter value for the version | Remove or adjust it in `server_configurations` |
