# Azure — Service Bus (`messaging/service-bus`)

A Service Bus namespace (Standard by default) with queues, topics and subscriptions defined from variables, entity-scoped send-only / listen-only SAS rules, and optional Entra ID data-plane role assignments.

## What this creates

- **Namespace** `sbns-<project>-<env>-<random>` (Standard; Basic = queues only; Premium = dedicated capacity):
  - **`minimum_tls_version = "1.2"`**, system-assigned identity
  - `local_auth_enabled` (SAS keys) is a variable, on by default for the SAS rules below
- **Queues** from `queues` (default `orders`): max delivery count 10, lock 1 minute, TTL 14 days, dead-lettering on expiry, optional sessions and duplicate detection.
- **Topics** from `topics` (default `order-events`) and their **subscriptions** (default `billing`, `shipping`), each with its own delivery count, lock and dead-lettering.
- **Least-privilege SAS rules** (`create_sas_rules`): every queue and topic gets a `send` rule (Send only) and a `listen` rule (Listen only). None has Manage, and none is created at namespace scope (the built-in `RootManageSharedAccessKey` stays unused).
- **Entra ID role assignments** from `role_assignments`: Azure Service Bus Data Sender / Receiver / Owner on a queue, a topic or the namespace.

## Architecture

```mermaid
flowchart LR
  api[API<br/>Data Sender] -->|send| q[[queue: orders]]
  q -->|receive| worker[Worker<br/>Data Receiver]
  q -. after 10 failures .-> dlq[[orders/$deadletterqueue]]
  pub[Order service] -->|send| t{{topic: order-events}}
  t --> s1[[subscription: billing]]
  t --> s2[[subscription: shipping]]
  s1 --> billing[Billing service]
  s2 --> shipping[Shipping service]
  subgraph ns[sbns-acme-dev-xxxx · Standard · TLS 1.2]
    q
    dlq
    t
    s1
    s2
  end
```

## Prerequisites

- Terraform >= 1.10 and the Azure CLI, signed in: `az login` and `az account set --subscription "<name or ID>"`.
- azurerm 5.x needs a subscription ID for plan/apply (not for `terraform validate`): set `subscription_id`, or `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)`; with neither, the az CLI default subscription is used.
- Permissions: **Contributor** on the resource group; **User Access Administrator** (or Owner) as well when `role_assignments` is set.
- Resource Providers: azurerm 5.x registers none automatically. This folder registers **`Microsoft.ServiceBus`**. Without register permission, set `resource_providers_to_register = []` and run:

  ```bash
  az provider register --namespace Microsoft.ServiceBus
  ```

- Apply first: `foundation/resource-group` (or `create_resource_group = true`). Optional: `foundation/rbac-identity` or `compute/*` for the principal IDs in `role_assignments`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `create_resource_group` | Create a new resource group for this folder instead of using an existing one. | `bool` | `false` | no |
| `create_sas_rules` | Create a send-only and a listen-only SAS rule on every queue and topic (least privilege, no Manage). | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `local_auth_enabled` | Allow SAS (shared access key) authentication. Needed for the SAS rules below; set false (and create_sas_rules = false) to accept Entra ID tokens only. | `bool` | `true` | no |
| `location` | Azure region of the Service Bus namespace. | `string` | `"eastus"` | no |
| `premium_messaging_units` | Premium only: messaging units (1, 2, 4, 8 or 16). | `number` | `1` | no |
| `queues` | Queues keyed by name. Messages that fail max_delivery_count times or expire (default_message_ttl, ISO 8601) go to the dead-letter queue. Session and duplicate-detection settings cannot be changed later. | `map(object({ max_delivery_count = optional(number, 10) lock_duration = optional(string, "PT1M") default_message_ttl = optional(string, "P14D") dead_lettering_on_message_expiration = optional(bool, true) requires_session = optional(bool, false) requires_duplicate_detection = optional(bool, false) max_size_in_megabytes = optional(number, 1024) }))` | `{ orders = {} }` | no |
| `resource_group_name` | Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = "rg-&lt;project&gt;-&lt;environment&gt;-sb". | `string` | `null` | no |
| `resource_providers_to_register` | Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission. | `list(string)` | `["Microsoft.ServiceBus"]` | no |
| `role_assignments` | Entra ID data-plane roles keyed by label. Scope: the queue or topic named here, otherwise the namespace. Roles: Azure Service Bus Data Sender, Azure Service Bus Data Receiver, Azure Service Bus Data Owner. | `map(object({ principal_id = string role = string queue = optional(string) topic = optional(string) }))` | `{}` | no |
| `sku` | Namespace tier: Basic (queues only), Standard (queues + topics, the default), Premium (dedicated capacity, VNet, CMK, large messages). | `string` | `"Standard"` | no |
| `subscription_id` | Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription. | `string` | `null` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `topics` | Topics keyed by name, each with subscriptions keyed by name (every subscription gets its own copy of each message). Standard or Premium only. | `map(object({ default_message_ttl = optional(string, "P14D") requires_duplicate_detection = optional(bool, false) max_size_in_megabytes = optional(number, 1024) support_ordering = optional(bool, false) subscriptions = optional(map(object({ max_delivery_count = optional(number, 10) lock_duration = optional(string, "PT1M") default_message_ttl = optional(string, "P14D") dead_lettering_on_message_expiration = optional(bool, true) requires_session = optional(bool, false) })), {}) }))` | `{ order-events = { subscriptions = { billing = {} shipping = {} } } }` | no |

## Outputs

| Name | Description |
|------|-------------|
| `namespace_fqdn` | Fully qualified namespace for Entra ID clients (ServiceBusClient(fully_qualified_namespace, DefaultAzureCredential())). |
| `namespace_id` | Resource ID of the Service Bus namespace (role assignment scope, diagnostic settings target). |
| `namespace_name` | Name of the namespace. |
| `queue_ids` | Queue IDs keyed by name. |
| `resource_group_name` | Resource group of the namespace. |
| `sas_rule_ids` | IDs of the SAS rules keyed by &lt;entity&gt;/&lt;send\|listen&gt;. Get a connection string with az servicebus queue authorization-rule keys list (no secrets are output). |
| `subscription_ids` | Subscription IDs keyed by &lt;topic&gt;/&lt;subscription&gt;. |
| `topic_ids` | Topic IDs keyed by name. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/azure/messaging/service-bus
cp terraform.tfvars.example terraform.tfvars   # set project, owner, resource_group_name, queues, topics
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan

NS=$(terraform output -raw namespace_name)
RG=$(terraform output -raw resource_group_name)
az servicebus queue show -g "$RG" --namespace-name "$NS" -n orders --query countDetails
```

**Entra ID (preferred):** give the app identity a role, then connect with no secret:

```hcl
role_assignments = {
  api-send = { principal_id = "<api identity>", role = "Azure Service Bus Data Sender", queue = "orders" }
}
```

```python
ServiceBusClient("<namespace_fqdn output>", DefaultAzureCredential())
```

**SAS (when the client cannot use Entra ID):** read the connection string of the entity rule; it is never a Terraform output:

```bash
az servicebus queue authorization-rule keys list -g "$RG" --namespace-name "$NS" \
  --queue-name orders -n send --query primaryConnectionString -o tsv
```

Store it in `security/key-vault`, not in app settings.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Standard base charge (12.5 M operations included) | on | ~$10 |
| Operations above 13 M | on use | $0.80 per M (lower above 100 M) |
| Basic tier (queues only, instead of Standard) | off | $0.05 per M operations |
| Premium tier, 1 messaging unit | off | ~$677 |
| **Total (defaults)** | | **~$10** |

Prices are estimates for eastus. Check the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroy deletes every queue, topic and **all messages in them** (dead-letter queues included). Drain or export messages you need first.
- Namespace names are global; a deleted name can be reused after a few minutes.

## Security notes

- Secure by default: TLS 1.2 minimum, no Manage rights anywhere, SAS rules scoped to one entity and one right (send or listen), dead-lettering so poison messages are kept for inspection instead of retried forever.
- Prefer Entra ID: assign Data Sender / Receiver on the single queue or topic, then set `local_auth_enabled = false` and `create_sas_rules = false` so no key can be leaked (clears checkov CKV_AZURE_203).
- Standard has no network isolation: IP firewall, private endpoints and customer-managed keys need **Premium** (checkov CKV_AZURE_204 / CKV_AZURE_201 / CKV_AZURE_199 are skipped with that reason). For production data that must stay private, set `sku = "Premium"` and add a private endpoint.
- SAS keys are never Terraform outputs; rotate them with `az servicebus queue authorization-rule keys renew`.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `Topics need the Standard or Premium tier` (validation) | `sku = "Basic"` with topics | Use Standard, or `topics = {}` |
| `The namespace name ... is already in use` / `NamespaceNameNotAvailable` | Global name taken | Apply again (new random suffix) or change `project` |
| `requires_session` / `requires_duplicate_detection` change forces replacement | Fixed at creation | Accept the replacement (queue is recreated empty) or create a new queue |
| `Unauthorized ... claim(s) 'Send' required` | Client uses a listen rule, or the Entra role is missing / not propagated | Use the `send` rule, or wait a few minutes after the role assignment |
| `LocalAuthDisabled` / SAS connection fails | `local_auth_enabled = false` | Use Entra ID, or turn local auth back on |
| Messages pile up in `$DeadLetterQueue` | Consumer failed `max_delivery_count` times or TTL expired | Inspect with Service Bus Explorer in the portal, fix the consumer, resubmit |
