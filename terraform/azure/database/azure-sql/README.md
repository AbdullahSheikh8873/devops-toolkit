# Azure — Azure SQL Database (`database/azure-sql`)

A logical SQL server with an Entra ID admin and a generated SQL admin password stored in Key Vault, one database (Basic by default, or serverless General Purpose), firewall rules, TDE, short-term backups and optional auditing to a storage account.

## What this creates

- **Logical SQL server** `sql-<project>-<env>-<random>` (version 12.0):
  - **`minimum_tls_version = "1.2"`**, connection policy Default
  - **Entra ID admin** (`entra_admin_object_id`, default: the identity running Terraform); optional Entra-only authentication
  - **SQL admin** `sqladmin` with a **generated 32-char password** (`random_password`), written to **Key Vault** as `<server>-admin-password` when `key_vault_id` is set; never output
  - system-assigned managed identity (used for keyless auditing)
- **Transparent Data Encryption** (service-managed key), declared explicitly so it stays on.
- **Firewall rules** from `firewall_rules` (empty = no internet access), optional `AllowAllWindowsAzureIps` (`allow_azure_services`, off) and VNet rules for subnets with the `Microsoft.Sql` service endpoint.
- **Database** `sqldb-<project>-<env>`:
  - `Basic` (5 DTU, 2 GB) by default; `GP_S_Gen5_1` = **serverless** General Purpose with auto-pause after 60 min and 0.5 vCore minimum
  - point-in-time restore for 7 days, backups on locally redundant storage (`backup_storage_redundancy`)
  - optional CanNotDelete lock
- Optional **auditing** (`auditing_storage_account_id`): server audit logs to blob storage via **`blob_storage_endpoint`** (the azurerm 5.x name; `storage_endpoint` was removed), authenticated with the server identity (**Storage Blob Data Contributor**), 90-day retention.

## Architecture

```mermaid
flowchart LR
  dev[Engineer IP<br/>firewall_rules] -->|TDS 1433, TLS 1.2| sql[sql-acme-dev-xxxx]
  app[App managed identity] -->|Entra ID token| sql
  vnet[snet-app<br/>service endpoint] -. VNet rule .-> sql
  sql --> db[(sqldb-acme-dev<br/>Basic / serverless<br/>TDE, PITR 7 d)]
  tf[Terraform] -->|generated password| kv[(Key Vault)]
  sql -. managed identity .-> st[(audit storage)]
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **SQL Server Contributor** (or Contributor) on the resource group; **Key Vault Secrets Officer** on the vault (to write the password); **User Access Administrator** on the audit storage account (role assignment).
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.Sql`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.Sql
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`), `security/key-vault` (recommended), optional `storage/storage-account` for auditing and `foundation/vnet` for VNet rules.
- `sqlcmd` (go-sqlcmd) or Azure Data Studio / SSMS to connect.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `administrator_login` | SQL authentication admin login. Its generated password goes to Key Vault (key_vault_id). | `string` | `"sqladmin"` | no |
| `allow_azure_services` | Add the 0.0.0.0 rule that lets every Azure service (in any tenant) through the firewall. Prefer allowed_subnet_ids or a private endpoint. | `bool` | `false` | no |
| `allowed_subnet_ids` | Subnets (with the Microsoft.Sql service endpoint) allowed to connect, keyed by label (from foundation/vnet). | `map(string)` | `{}` | no |
| `auditing_retention_in_days` | Days audit logs are kept in the storage account (0 = forever). | `number` | `90` | no |
| `auditing_storage_account_id` | Storage account for server audit logs (storage/storage-account: terraform output -raw storage_account_id). The server's managed identity gets Storage Blob Data Contributor; no account key is used. Null = auditing off. | `string` | `null` | no |
| `backup_retention_days` | Point-in-time restore window in days (Basic: max 7). | `number` | `7` | no |
| `backup_storage_redundancy` | Backup storage redundancy: Local (cheapest), Zone, Geo (geo-restore to another region) or GeoZone. | `string` | `"Local"` | no |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `database_name` | Database name. Null = "sqldb-&lt;project&gt;-&lt;environment&gt;". | `string` | `null` | no |
| `database_sku_name` | Database SKU. Basic (5 DTU, 2 GB, ~$5/month) is the cheapest; GP_S_Gen5_1 is serverless General Purpose (1 vCore max, auto-pause, billed per second of use + storage); S0/S1, GP_Gen5_2 ... for steady load. | `string` | `"Basic"` | no |
| `enable_delete_lock` | Put a CanNotDelete management lock on the database. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `entra_admin_login` | Display name of the Entra ID admin (the group or user name). Null = "terraform-deployer". | `string` | `null` | no |
| `entra_admin_object_id` | Object ID of the Entra ID admin (best: a group of DBAs). Null = the identity running Terraform. | `string` | `null` | no |
| `entra_authentication_only` | Disable SQL authentication entirely (Entra ID only). Recommended for production once apps use managed identities. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `firewall_rules` | Server firewall rules keyed by name, e.g. { office = { start_ip_address = "203.0.113.10", end_ip_address = "203.0.113.10" } }. Empty = nobody from the internet. | `map(object({ start_ip_address = string end_ip_address = string }))` | `{}` | no |
| `key_vault_id` | Key Vault that stores the generated SQL admin password (security/key-vault: terraform output -raw key_vault_id). The caller needs Key Vault Secrets Officer on it. Null = the password only lives in Terraform state. | `string` | `null` | no |
| `location` | Azure region of the logical SQL server and database. | `string` | `"eastus"` | no |
| `max_size_gb` | Maximum database size in GB (Basic allows up to 2). | `number` | `2` | no |
| `public_network_access_enabled` | Keep the public endpoint (only firewall_rules / allowed_subnet_ids get in). False = private endpoint access only. | `bool` | `true` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-sql". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.Sql"]` | no |
| `serverless_auto_pause_delay_in_minutes` | Serverless (GP_S_*) only: minutes of inactivity before the database pauses (-1 = never). The first connection after a pause takes ~1 minute. | `number` | `60` | no |
| `serverless_min_capacity` | Serverless (GP_S_*) only: minimum vCores while running. | `number` | `0.5` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `zone_redundant` | Spread replicas across availability zones (General Purpose / Business Critical / Premium only; extra cost). | `bool` | `false` | no |

## Outputs

| Name | Description |
|------|-------------|
| `admin_password_secret_id` | Versionless Key Vault secret ID of the SQL admin password (null without key_vault_id). Read it with az keyvault secret show --id &lt;id&gt;. |
| `administrator_login` | SQL admin login (the password is in Key Vault, see admin_password_secret_id). |
| `database_id` | Resource ID of the database (target for diagnostic settings and metric alerts). |
| `database_name` | Name of the database. |
| `entra_connection_string` | ADO.NET connection string with Entra ID authentication (no password): use it from apps with a managed identity. |
| `resource_group_name` | Resource group of the SQL server. |
| `server_fqdn` | Server host name for connection strings (&lt;name&gt;.database.windows.net). |
| `server_id` | Resource ID of the logical SQL server. |
| `server_name` | Name of the logical SQL server. |
| `server_principal_id` | Principal ID of the server's system-assigned identity. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/database/azure-sql
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, key_vault_id, firewall_rules
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan

# Entra ID login (you are the Entra admin by default), no password needed:
sqlcmd -S "$(terraform output -raw server_fqdn)" -d "$(terraform output -raw database_name)" --authentication-method ActiveDirectoryDefault -Q "SELECT @@VERSION"

# SQL admin password from Key Vault:
az keyvault secret show --id "$(terraform output -raw admin_password_secret_id)" --query value -o tsv
```

Dependencies:

```bash
cd ../../security/key-vault && terraform output -raw key_vault_id                       # key_vault_id
cd ../../storage/storage-account && terraform output -raw storage_account_id            # auditing_storage_account_id
cd ../../foundation/vnet && terraform output -json subnet_ids | jq -r .app              # allowed_subnet_ids
```

Give an app's managed identity access (run as the Entra admin, in the database):

```sql
CREATE USER [app-acme-dev] FROM EXTERNAL PROVIDER;
ALTER ROLE db_datareader ADD MEMBER [app-acme-dev];
ALTER ROLE db_datawriter ADD MEMBER [app-acme-dev];
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Basic database (5 DTU, 2 GB) | on | ~$4.90 |
| Serverless GP_S_Gen5_1 (per vCore-second while running + storage) | off | ~$0.000145 / vCore-s; ~$5–20 for light dev use with auto-pause |
| S0 Standard (10 DTU) | off | ~$15 |
| Logical server, firewall, TDE, Entra admin | on | $0 |
| Backup storage (Local, within retention allowance) | on | ~$0 |
| Auditing logs in blob storage | off | ~$0.02 / GB |
| Microsoft Defender for SQL (not created here) | off | ~$15 / server |
| **Total (defaults)** | | **≈ $5** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- With `enable_delete_lock = true`, set it to `false` and apply first.
- A dropped database stays restorable from backups for its retention period (`restorable_dropped_database_ids` on the server) until the server itself is deleted.
- The Key Vault secret is deleted (soft delete keeps it recoverable for the vault's retention period).

## Security notes

- Secure by default: TLS 1.2+, TDE, no internet access until you add a firewall rule, no "Allow Azure services" rule, Entra ID admin, generated password kept out of outputs and stored in Key Vault, keyless auditing.
- Prefer **Entra ID** everywhere: apps connect with managed identities (`entra_connection_string`), people with their Entra accounts; then set `entra_authentication_only = true` so the SQL password becomes useless.
- The password is also in Terraform state: keep state in the `00-backend` account (Entra-only access).
- For production: `public_network_access_enabled = false` with a private endpoint, an Entra **group** as admin, auditing on, Microsoft Defender for SQL (vulnerability assessment; checkov CKV2_AZURE_2 / CKV2_AZURE_45 skipped for the default), `backup_storage_redundancy = "Geo"`, longer retention and `enable_delete_lock = true`.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `Cannot open server ... Client with IP address ... is not allowed` | Your IP is not in `firewall_rules` | Add it (`curl -s https://ifconfig.me`) and apply; changes take up to 5 minutes |
| `Login failed for user '<token-identified principal>'` | The Entra user has no database user | Connect as the Entra admin and `CREATE USER ... FROM EXTERNAL PROVIDER` |
| `ForbiddenByRbac` writing the Key Vault secret | Caller lacks Key Vault Secrets Officer | Grant it on the vault (`security/key-vault` role assignments) |
| `Auditing ... storage account ... is not accessible` | Identity role not propagated or storage firewall blocks it | Wait a few minutes; allow trusted services on the storage account (default bypass) |
| `The service objective 'Basic' does not support ... max size` | `max_size_gb` above the SKU limit | Basic ≤ 2 GB, S0 ≤ 250 GB |
| `Database is paused` / slow first connection | Serverless auto-pause | Retry after ~1 minute, or `serverless_auto_pause_delay_in_minutes = -1` |
