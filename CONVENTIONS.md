# devops-toolkit — Conventions

This file is the single source of truth for how this repository is built.
**Every phase, every contributor and every AI assistant reads this file first and follows it strictly.**
When a phase prompt and this file disagree, raise it; do not silently pick one.

- Goal: a production-grade library of Infrastructure-as-Code templates. A DevOps engineer copies **one folder**, runs it, and it works.
- Quality bar: what a senior DevOps engineer at an international company would publish on GitHub as a portfolio piece.
- Line endings: LF everywhere (`git config core.autocrlf input`). Work from WSL Ubuntu or Linux/macOS.

---

## 1. Repository layout

```text
devops-toolkit/
├── terraform/
│   ├── aws/<category>/<service>/      # e.g. terraform/aws/foundation/vpc/
│   └── azure/<category>/<service>/    # e.g. terraform/azure/compute/aks/
├── ansible/                           # Ansible project (section 7)
├── monitoring/                        # Prometheus + Grafana stack (section 8)
├── docs/                              # Getting started, credentials, troubleshooting
├── scripts/                           # Repo helpers (tfdocs.py)
└── .github/workflows/                 # CI: validation only, never plan/apply
```

- AWS categories: `00-backend`, `foundation`, `compute`, `networking`, `storage`, `database`, `messaging`, `security`, `monitoring`, `cicd`, `ai`.
- Azure categories: `00-backend`, `foundation`, `compute`, `networking`, `storage`, `database`, `security`, `messaging`, `monitoring`, `cicd`.
- `00-backend` is itself a service folder (no `<service>` sub-level).
- Folder names: lowercase kebab-case (`security-groups`, `billing-budgets`).
- An empty category folder holds a `.gitkeep`. Delete it once the first service folder lands in that category.

---

## 2. Terraform rules

### 2.1 Self-contained service folders

- Each service folder is **self-contained and independently runnable**: `cd` into it, then `terraform init && terraform apply` works with no other folder present.
- **No shared local modules** (`source = "../.."` is forbidden). Public registry modules are also avoided: write the resources directly so the code is readable and auditable.
- Dependencies on other services (e.g. `vpc_id`, `subnet_ids`, `security_group_ids`, `key_vault_id`) come in as **input variables**. Never use `terraform_remote_state` and never look them up by name or tag behind the user's back.
- The README shows exactly how to get each dependency from the other folder:

  ```bash
  cd ../../foundation/vpc && terraform output -raw vpc_id
  terraform output -json private_subnet_ids
  ```

- Small helper assets live inside the folder: `templates/` (user-data, cloud-init, policies), `src/` (Lambda / Function code), `scripts/`.

### 2.2 Required files in every service folder

| File | Purpose |
|---|---|
| `versions.tf` | `terraform { required_version = ">= 1.10" }` and every provider in `required_providers`, pinned with `~>` |
| `providers.tf` | Provider configuration (region / subscription, `default_tags` for AWS) |
| `main.tf` | Resources. Split into extra files by concern when large (`iam.tf`, `network.tf`, `logging.tf`, `locals.tf`, `data.tf`) |
| `variables.tf` | Every variable has `type` + `description`, plus `validation` wherever a wrong value is possible |
| `outputs.tf` | Every output has a `description`; mark secrets `sensitive = true` |
| `terraform.tfvars.example` | Every required variable plus the most useful optional ones, with comments. No real values |
| `backend.tf.example` | Remote backend snippet (see 2.9). The real `backend.tf` is created by the user |
| `README.md` | Follows the README template (section 3) |
| `.terraform.lock.hcl` | Provider lock file, **committed**, with checksums for `linux_amd64`, `darwin_arm64` and `windows_amd64` (see 2.11) |

### 2.3 Versions

Use the latest stable major version of every provider (checked on the Terraform Registry in 2026-12):

| Component | Constraint | Notes |
|---|---|---|
| Terraform | `>= 1.10` | 1.10 is needed for S3 native state locking (`use_lockfile`). Tested with 1.17.x |
| `hashicorp/aws` | `~> 6.0` | |
| `hashicorp/azurerm` | `~> 5.0` | 5.x is the current major. `subscription_id` is needed for plan/apply (not validate). Resource Providers are no longer auto-registered (see 2.5). Never use resources/attributes removed in 5.0 (see the azurerm 5.0 upgrade guide) |
| `hashicorp/azuread` | `~> 3.0` | Entra ID app registrations, federated credentials |
| `hashicorp/random` | `~> 3.6` | `random_password`, `random_id` |
| `hashicorp/archive` | `~> 2.6` | Lambda / Function zips |
| `hashicorp/tls` | `~> 4.0` | Only when a key or cert must be generated |
| `microsoft/azuredevops` | `~> 1.0` | Azure DevOps CI/CD folder |

A folder may tighten a constraint (e.g. `~> 6.20`) when it uses a resource that only exists from that minor version; say why in a comment.

### 2.4 Standard variables

Every service folder declares these (Azure uses `location` instead of `region`):

```hcl
variable "project" {
  type        = string
  description = "Short project name, used as the prefix of every resource name."
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.project))
    error_message = "project must be 2-21 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "environment" {
  type        = string
  description = "Deployment environment."
  default     = "dev"
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "owner" {
  type        = string
  description = "Team or person responsible for these resources (used in tags)."
}

variable "region" {          # Azure: variable "location" { default = "eastus" }
  type        = string
  description = "AWS region to deploy into."
  default     = "us-east-1"
}

variable "tags" {
  type        = map(string)
  description = "Extra tags merged into the default tags."
  default     = {}
}
```

- Defaults: AWS region `us-east-1`, Azure location `eastus`.
- Prefer `object(...)` / `map(object(...))` with `optional()` attributes over loose `map(any)`.
- Lists that drive resources use `for_each` (keyed maps or `toset`), not `count`, so that removing one item does not recreate the others. `count` is only for on/off toggles (`count = var.enable_x ? 1 : 0`).

### 2.5 Tags

**AWS** — `providers.tf`:

```hcl
provider "aws" {
  region = var.region

  default_tags {
    tags = merge(var.tags, {
      Project     = var.project
      Environment = var.environment
      Owner       = var.owner
      ManagedBy   = "Terraform"
    })
  }
}
```

Only add a per-resource `tags` block for a `Name` tag or resource-specific tags.

**Azure** — a local applied to every taggable resource:

```hcl
locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })
}
# every resource:  tags = local.common_tags
```

Azure provider block (azurerm 5.x):

```hcl
provider "azurerm" {
  features {}

  # null => ARM_SUBSCRIPTION_ID env var, then the az CLI default subscription.
  # Required for plan/apply, not for `terraform validate`.
  subscription_id = var.subscription_id

  # 5.x registers no Resource Providers by default ("none"). Register only what this folder needs.
  resource_providers_to_register = var.resource_providers_to_register
}

variable "subscription_id" {
  type        = string
  description = "Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription."
  default     = null
}

variable "resource_providers_to_register" {
  type        = list(string)
  description = "Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission."
  default     = ["Microsoft.Network"] # per folder: exactly the providers it uses, e.g. Microsoft.ContainerService for AKS
}
```

- Every Azure README lists the folder's Resource Providers with the manual alternative: `az provider register --namespace <ns>`.
- Leave `features { enhanced_validation { ... } }` at its 5.x default (off).

### 2.6 Naming

- AWS: `"${var.project}-${var.environment}-<resource>"`, built once in `locals { name_prefix = "${var.project}-${var.environment}" }`. Example: `acme-dev-vpc`, `acme-dev-alb-sg`.
- Azure: Cloud Adoption Framework (CAF) abbreviation first: `"<abbr>-${var.project}-${var.environment}"` plus a region or instance suffix where useful.

  | Resource | Abbr. | Example |
  |---|---|---|
  | Resource group | `rg` | `rg-acme-dev` |
  | Virtual network | `vnet` | `vnet-acme-dev` |
  | Subnet | `snet` | `snet-app` |
  | Network security group | `nsg` | `nsg-acme-dev-web` |
  | Public IP | `pip` | `pip-acme-dev-lb` |
  | Load balancer | `lbe` / `lbi` | `lbe-acme-dev` |
  | Application gateway | `agw` | `agw-acme-dev` |
  | Virtual machine / scale set | `vm` / `vmss` | `vm-acme-dev-web01` |
  | AKS cluster | `aks` | `aks-acme-dev` |
  | App Service plan / web app | `asp` / `app` | `app-acme-dev` |
  | Function app | `func` | `func-acme-dev` |
  | Key Vault | `kv` | `kv-acme-dev-x7k2` |
  | Storage account | `st` | `stacmedevx7k2` |
  | Container registry | `cr` | `cracmedevx7k2` |
  | Log Analytics / App Insights | `log` / `appi` | `log-acme-dev` |
  | Managed identity | `id` | `id-acme-dev-app` |

- Globally unique names (storage accounts, container registries, key vaults, S3 buckets) get a short `random_id` / `random_string` suffix. Storage accounts and registries: 3–24 chars, lowercase letters and digits only (no hyphens). Key vaults: 3–24 chars.

### 2.7 Cost safety

- Defaults are always the **cheapest option that works**: `t3.micro` / `t4g.micro`, `Standard_B2ats_v2` (`Standard_B2als_v2` where 4 GiB is the minimum, e.g. AKS system pools; B-series v1 sizes such as B1s/B2s are being retired, so do not use them), Basic / serverless tiers, single AZ where possible, minimal retention.
- Expensive features sit behind `enable_*` booleans that **default to `false`**: NAT Gateway, Multi-AZ, interface VPC endpoints, WAF, Container Insights, Performance Insights, geo-replication, premium SKUs, etc.
- `deletion_protection`, `prevent_destroy`-style safety and `skip_final_snapshot` are **variables**. Defaults favour easy cleanup for practice; the README tells production users which ones to flip.
- Every README has an estimated monthly cost section (section 3).

### 2.8 Security

- No hardcoded secrets, passwords, access keys, account IDs, subscription IDs, tenant IDs or ARNs containing them. Use variables and data sources (`aws_caller_identity`, `aws_partition`, `azurerm_client_config`).
- Encryption at rest is **on by default** (KMS / SSE / platform-managed keys, with an optional customer-managed key variable).
- Least-privilege IAM / RBAC: build AWS policies with `aws_iam_policy_document`; no `"*"` actions on `"*"` resources unless the AWS API needs it (document why).
- Ingress from `0.0.0.0/0` is allowed **only** on ports 80/443 of load balancers / public edge services. Everything else comes from a security group or a CIDR variable.
- SSH / RDP source CIDRs are a **required** variable (`ssh_allowed_cidrs`, no default). Prefer SSM Session Manager / Azure Bastion over open SSH.
- Passwords are generated with `random_password` and stored in **AWS Secrets Manager** or **Azure Key Vault** (or use the service's managed-password feature, e.g. RDS `manage_master_user_password`). Never output a password unless `sensitive = true` and it is really needed.
- Enforce TLS (bucket policies denying non-TLS, `min_tls_version = "TLS1_2"`, HTTPS-only).
- Public access is off by default (S3 block public access, storage account public access disabled, databases not publicly accessible).
- IMDSv2 required on EC2 / launch templates.
- Real `terraform.tfvars`, `*.tfstate`, `backend.tf` and `.terraform/` are **never committed** (enforced by `.gitignore`).
- A Checkov finding that is accepted on purpose (usually a cost-saving default) is suppressed inline with a reason: `#checkov:skip=CKV_AWS_144:Cross-region replication is out of scope for a template`. Every skip and `tflint-ignore` must suppress a real finding: remove the line, rerun the tool, and leave it out if nothing is reported.

### 2.9 Remote state

- `terraform/aws/00-backend` and `terraform/azure/00-backend` bootstrap state storage and themselves use local state.
- Every other folder ships a `backend.tf.example`; the user copies it to `backend.tf`. Key convention: `<cloud>/<category>/<service>/terraform.tfstate`.

AWS (S3 native locking, Terraform >= 1.10):

```hcl
terraform {
  backend "s3" {
    bucket       = "<project>-<env>-tfstate-<suffix>"
    key          = "aws/foundation/vpc/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
```

Azure:

```hcl
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-<project>-tfstate"
    storage_account_name = "st<project>tfstate<suffix>"
    container_name       = "tfstate"
    key                  = "azure/foundation/vnet/terraform.tfstate"
    use_azuread_auth     = true
  }
}
```

### 2.10 Code style

- `terraform fmt` clean. One resource type per logical block; blank line between resources.
- Resource local names describe the role, not the type: `aws_security_group.alb`, not `aws_security_group.this_sg`. Use `this` only when a folder has exactly one resource of that type.
- Prefer separate rule / association resources over inline blocks (e.g. `aws_vpc_security_group_ingress_rule`, `aws_s3_bucket_versioning`).
- `locals.tf` / `locals {}` for computed names and tag maps; no repeated string building.
- Comments explain *why*, not *what*.

### 2.11 Provider lock files and plugin cache

- Every service folder commits its `.terraform.lock.hcl`, so `terraform init` installs the same checksum-verified provider versions on every machine and in CI.
- Generate or refresh it (new folder, provider added, provider upgrade) for all three platforms, otherwise users on a missing platform get a checksum error:

  ```bash
  terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=windows_amd64
  ```

  Folders that pin the same provider constraint get identical provider blocks, so a block may be copied from another folder's lock file. `terraform init -backend=false` must then leave the file unchanged.
- Speed up `init` with a shared plugin cache (one-time setup per machine; CI sets `TF_PLUGIN_CACHE_DIR` instead):

  ```bash
  mkdir -p ~/.terraform.d/plugin-cache
  echo 'plugin_cache_dir = "$HOME/.terraform.d/plugin-cache"' >> ~/.terraformrc
  ```

---

## 3. README template (every service folder)

Sections in **exactly** this order:

1. **What this creates** — bullet list of resources and important defaults.
2. **Architecture** — short Mermaid diagram (`flowchart LR`).
3. **Prerequisites** — CLI tools, credentials, permissions, and which other folders must be applied first.
4. **Inputs** — table (Name | Description | Type | Default | Required).
5. **Outputs** — table (Name | Description).
6. **Usage** — copy-paste commands:

   ```bash
   cp terraform.tfvars.example terraform.tfvars   # edit values
   cp backend.tf.example backend.tf                # optional: remote state
   terraform init
   terraform plan -out tfplan
   terraform apply tfplan
   ```

   Plus how to fetch each dependency input from another folder with `terraform output`.
7. **Estimated monthly cost** — USD table for the default settings and for the expensive toggles, followed by: *"Prices are estimates for us-east-1 / eastus. Check the [AWS Pricing Calculator](https://calculator.aws/) / [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) for your usage."*
8. **Destroy** — `terraform destroy` plus any manual cleanup (non-empty buckets, retained snapshots, soft-deleted Key Vaults, etc.).
9. **Security notes** — what is secure by default and what to change for production.
10. **Common errors & fixes** — table (Error | Cause | Fix).

Inputs and Outputs tables are generated by terraform-docs (config in `.terraform-docs.yml`) between these markers, which sit where sections 4 and 5 belong:

```markdown
<!-- BEGIN_TF_DOCS -->
<!-- END_TF_DOCS -->
```

---

## 4. Validation (end of every phase, for every folder touched)

Run from WSL / Linux in each service folder:

```bash
terraform fmt -recursive
terraform init -backend=false -input=false
terraform validate
tflint --init --config "$(git rev-parse --show-toplevel)/.tflint.hcl"   # if tflint is installed
tflint --config "$(git rev-parse --show-toplevel)/.tflint.hcl"
```

- Fix **every** error before finishing a phase. Warnings are fixed or justified.
- **Never run `terraform plan` against real accounts, and never run `terraform apply`.** Applying is the user's job.
- Clean up afterwards: `.terraform/` is never committed. `.terraform.lock.hcl` is committed and must not change during validation (see 2.11).
- CI (`.github/workflows/terraform-ci.yml`) runs the same checks on every folder that contains `versions.tf`.

---

## 5. Git

- One commit per phase, Conventional Commits:
  - `chore: phase 0 repo skeleton and standards`
  - `feat(aws): phase 1 foundation services`
  - `feat(azure): phase 5 foundation and compute`
  - `docs: final review and portfolio README`
- Never commit secrets, state, real tfvars, vault files or `.env` files. `pre-commit run --all-files` should pass before committing when pre-commit is installed.
- Default branch: `main`.

---

## 6. Tooling

| Tool | Config file | Used by |
|---|---|---|
| tflint (+ aws, azurerm rulesets) | `.tflint.hcl` | local validation, pre-commit, CI |
| terraform-docs | `.terraform-docs.yml` | pre-commit (README Inputs/Outputs) |
| `scripts/tfdocs.py` | — | README Inputs/Outputs when terraform-docs is not installed: `python3 scripts/tfdocs.py <folder>...` |
| pre-commit | `.pre-commit-config.yaml` | local hooks |
| Checkov | `.pre-commit-config.yaml` | static security scan |
| ansible-lint | `ansible/.ansible-lint`, `.pre-commit-config.yaml`, CI | Ansible |
| Molecule (+ docker driver) | `ansible/roles/<role>/molecule/default/` | Ansible role tests, CI |
| promtool, amtool, loki, alloy, blackbox_exporter (from their images), helm | `monitoring/validate.sh` | Monitoring, CI |
| GitHub Actions | `.github/workflows/*.yml` | CI, validation only |

The rules for Ansible are in section 7, the rules for monitoring in section 8.

---

## 7. Ansible rules

`ansible/` is one Ansible project: a DevOps engineer copies a role (or the whole folder) and runs it.

### 7.1 Versions and tooling

| Component | Version | Notes |
|---|---|---|
| ansible-core | `>= 2.17` | Tested with 2.21. `min_ansible_version: "2.17"` in every role's meta |
| ansible-lint | `>= 26` | `profile: production`, `strict: true`, `offline: true` (`ansible/.ansible-lint`) |
| Molecule | `>= 26` + `molecule-plugins[docker]` | Docker driver, Ubuntu 22.04 + 24.04 platforms |
| Collections | `ansible/requirements.yml` | Minimum versions with `>=`. Installed by `make install` into `~/.ansible/collections`, never committed. MySQL modules come from `ansible.mysql` (community.mysql 5.x only redirects there) |

### 7.2 Layout

```text
ansible/
├── ansible.cfg  requirements.yml  Makefile  .ansible-lint  README.md
├── inventories/<env>/hosts.yml, group_vars/all.yml, group_vars/all/vault.yml.example, group_vars/<group>.yml, host_vars/
├── inventories/aws_ec2.yml  inventories/azure_rm.yml     # dynamic, groups from tags Role / Environment
├── playbooks/<role-name>.yml + site, bootstrap, k8s-cluster, monitoring, update-servers
└── roles/<role_name>/  defaults/ vars/ tasks/ handlers/ templates/ files/ meta/ molecule/default/ README.md
```

- Role names are snake_case (`ssh_hardening`, `node_exporter`): ansible-lint's `role-name` rule rejects hyphens.
  Playbook file names are kebab-case (`ssh-hardening.yml`), one per role.
- Inventory group names are snake_case and equal to the `Role` tag value used by the dynamic inventories
  (`web`, `docker_hosts`, `k8s_control_plane`, ...).
- `ansible.cfg` is ignored in world-writable directories (WSL `/mnt/*`): the Makefile exports `ANSIBLE_CONFIG`.

### 7.3 Role standards

- **Self-contained**: `dependencies: []` in `meta/main.yml`. A role never includes another role; playbooks combine them.
- **Ubuntu 22.04 / 24.04 only**: the first task asserts `ansible_facts['distribution'] == 'Ubuntu'` and the release
  (`jammy`, `noble`) and fails with a clear message otherwise. `meta/main.yml` lists exactly those platforms.
- **FQCN everywhere** (`ansible.builtin.apt`, `community.general.ufw`), including `import_tasks`, `meta` and handlers.
- **Facts via `ansible_facts['name']`**, never the injected `ansible_<name>` variables (deprecated in ansible-core 2.20).
- **Variables**: every user-facing variable is in `defaults/main.yml` with a comment above it and the `<role_name>_`
  prefix (also for `register` and `set_fact`, including Molecule playbooks). Internal constants (supported releases,
  architecture maps, computed values) go in `vars/main.yml` under the same prefix.
- **Idempotent**: a second run reports `changed=0` (Molecule's idempotence step enforces it). `command` / `shell` always
  have `creates`, `removes` or `changed_when`; read-only commands use `changed_when: false` and `check_mode: false`.
- **Handlers for restarts**, notified only on change. Config files are validated before they can restart a service
  (`validate:` on the template, or a validation handler that `listen`s on the same topic before the restart handler:
  `sshd -t`, `nginx -t`, `promtool check`, `fail2ban-client --test`, `visudo -cf`, `dockerd --validate`).
- **Check-mode friendly**: `--check --diff` works on configured and on fresh hosts (Molecule runs a check pass on a
  fresh container before converging). The APT cache refresh and the `python3-debian` helper that
  `deb822_repository` needs run with `check_mode: false` (fresh cloud images have no package lists). Everything that
  needs a package, repository, directory or download created earlier in the same run sits in a block with
  `when: <result> is not changed or not ansible_check_mode` (`<result>` = the registered install / repository /
  download task), so a dry run on a fresh host stops cleanly where the real run would install. No `ignore_errors`.
- **Third-party APT repositories** use `ansible.builtin.deb822_repository` with `signed_by` (never `apt-key`); the
  package install refreshes the cache only when the repository changed.
- **Downloaded binaries** are verified with `get_url` `checksum: sha256:<release sha256sums URL>` and unpacked into a
  versioned directory, so a version bump is a clean upgrade.
- **Containers**: kernel-level work (sysctl apply, swapon, modprobe, time daemons) is skipped when
  `ansible_facts['virtualization_type']` is a container type, so the role can be tested with Molecule.
- **Files**: `owner`, `group` and a quoted octal `mode` (`"0644"`) on every file, template and copy task. Managed files
  start with a `Managed by Ansible (role: <name>)` comment.
- **Tags**: every role application in every playbook is tagged with the role name.
- **README.md** per role: what it does, variables table, example, notes (tags, caveats).

### 7.4 Playbooks

- One playbook per role: `hosts: "{{ target | default('<group>') }}"`, `become: true` at play level, role tagged.
- `site.yml` (full stack by group, imports the others), `bootstrap.yml` (common, users, ssh_hardening, firewall),
  `k8s-cluster.yml` (control plane, then workers, join command passed through `hostvars`), `monitoring.yml`,
  `update-servers.yml` (`serial`, `max_fail_percentage: 0`, reboot only when `/var/run/reboot-required` exists).
- Every play and task has a name starting with an uppercase letter; Jinja only at the end of a name.

### 7.5 Secrets

- Secrets live **only** in `inventories/<env>/group_vars/all/vault.yml`, encrypted with ansible-vault. Real vault files
  and vault password files are gitignored; `vault.yml.example` holds placeholders (`CHANGE_ME`).
- Vault variables are prefixed `vault_` and referenced from plain group vars (`password: "{{ vault_mysql_app_password }}"`).
- No default passwords in roles: a role that needs one asserts it is set. Tasks that handle secrets use `no_log: true`.
- Molecule scenarios may use throwaway test values, marked with a `Test-only value` comment.
- Security defaults mirror section 2.8: SSH key-only, SSH sources are an explicit CIDR list, firewall default-deny,
  services bind to localhost unless a variable opens them.

### 7.6 Validation (end of every phase that touches `ansible/`)

```bash
cd ansible
make install                  # collections from requirements.yml
make lint                     # ansible-lint (production profile, strict) + ansible-playbook --syntax-check on every playbook
make molecule ROLE=<role>     # Docker: syntax, create, check mode, converge, idempotence, verify, destroy
```

- Fix **every** lint and syntax error. Never run playbooks against real hosts during validation.
- CI (`.github/workflows/ansible-ci.yml`) runs `ansible-lint`, the syntax checks and Molecule for every role on every change under `ansible/`.

---

## 8. Monitoring rules

`monitoring/` holds one Docker Compose stack and the Helm values for the same tools on Kubernetes.

### 8.1 Layout

```text
monitoring/
├── docker-compose/
│   ├── docker-compose.yml  .env.example
│   ├── prometheus/    prometheus.yml, rules/*.yml, tests/*.yml, targets/<job>/*.yml
│   ├── alertmanager/  alertmanager.yml, templates/*.tmpl
│   ├── blackbox/  loki/  alloy/
│   └── grafana/provisioning/  datasources/, dashboards/provider.yml, dashboards/json/*.json
├── kubernetes/<chart>/  values.yaml + install.sh     # kube-prometheus-stack, loki, alloy; examples/
├── exporters/README.md
├── validate.sh
└── README.md
```

### 8.2 Versions

- Every image is pinned to an exact version (`v3.13.7`), never `latest`, `v3` or no tag. Chart versions are pinned as
  `CHART_VERSION` in each `install.sh`. Before a bump, read the upstream changelog and run `validate.sh`.
- Prometheus follows the **LTS** line, the same one as the Ansible `prometheus` role. Everything else: latest stable.
- Logs are collected with **Grafana Alloy**. Promtail is end-of-life and not used.
- Current registries: cAdvisor from `ghcr.io/google/cadvisor`, the Loki chart from `grafana-community`.

### 8.3 Docker Compose

- Every service has `restart: unless-stopped`, log rotation, `no-new-privileges`, a memory limit and a healthcheck.
  Drop all capabilities and add back only what is needed, with a comment. A missing healthcheck needs a comment and a
  replacement (Loki: blackbox probe on `/ready`, because its image has no shell).
- One bridge network. Only UIs are published, on `${BIND_ADDRESS:-127.0.0.1}`.
- State lives in named volumes, configuration in read-only bind mounts.

### 8.4 Labels: the contract between metrics, logs, alerts and Ansible

- node_exporter targets always have `job="node"`, port 9100 and `instance` = the Ansible inventory host name (or the VM
  name), never `ip:port`. Logs carry the same value as `host`.
- Other exporters set `job` to the service (`mysql`, `postgresql`, `redis`, `nginx`). Probes use `blackbox-<type>`.
- New targets go into `targets/<job>/` files (file_sd), not into `prometheus.yml`.
- Loki labels stay low-cardinality: no IDs, paths, users or IP addresses as labels.

### 8.5 Alerts and rules

- Alert names are CamelCase. Every alert has a `severity` label (`critical` = act now, `warning` = act today, `info`,
  `none`) and `summary` + `description` annotations. Severity alone decides the route.
- `for` is set unless the expression already looks back over a window.
- Recording rules are named `level:metric:operation`; ratios are 0-1.
- Every alert with non-trivial logic has a `promtool test rules` case, including one that must **not** fire.
- The node alerts are identical in `rules/node-alerts.yml`, the Ansible role's `prometheus_alert_rules` and the
  kube-prometheus-stack values. `validate.sh` compares them: change all three together.

### 8.6 Dashboards

- Provisioned from JSON in Git and read-only in the UI. File name = dashboard title in kebab-case, stable `uid`, `id: null`.
- Data sources are referenced by the fixed uids `prometheus`, `loki` and `alertmanager`, in Compose and Kubernetes.
- One unit per panel, no dual axes. Red, orange and green only mean state. Panels say why they can be empty (`noValue`).
- Community dashboards keep their licence and source revision (`dashboards/README.md`).

### 8.7 Secrets

- Only in `.env` (gitignored) and Kubernetes Secrets. `.env.example` holds `CHANGE_ME` placeholders.
- Passed as files (Compose `secrets`, `*_file` options) wherever the tool supports it.
- Prometheus, Alertmanager, Loki and Alloy have no login: never expose them publicly.

### 8.8 Validation (end of every phase that touches `monitoring/`)

```bash
./monitoring/validate.sh      # compose config, promtool, amtool, loki, alloy, blackbox, dashboards, helm if installed
```

- Config checks run from the images pinned in `docker-compose.yml`, so no local promtool or amtool is needed.
- After changing images or wiring, also start the stack once, check that every Prometheus target is up, and remove it
  with `docker compose down -v`.
- CI (`.github/workflows/monitoring-ci.yml`) runs the same script with helm required. It never starts the stack.
