# DevOps Toolkit — Claude Code Prompts (Phase-wise)

## Pehle ye setup karein (sirf aik dafa)

WSL Ubuntu terminal mein:

```bash
mkdir -p ~/devops-toolkit && cd ~/devops-toolkit
git init
# Ye PROMPTS.md file isi folder mein rakh dein
```

Phir Claude desktop app → Code → folder `~/devops-toolkit` (WSL) open karein.

Tools check kar lein (nahi hain to Phase 0 mein Claude Code bata dega):
`terraform -version`, `ansible --version`, `docker --version`, `tflint --version`

## Kaise chalana hai

- **Aik waqt mein sirf aik phase.** Har phase ka prompt copy kar ke Claude Code ko dein.
- Shortcut: Claude Code ko bas itna likh dein: `PROMPTS.md ka Phase 1 karo`.
- Har phase ke baad Claude Code khud `terraform validate` chalayega aur git commit karega. Aap result check kar ke agla phase chalayein.
- Agar context bhar jaye to naya chat shuru karein. `CONVENTIONS.md` har phase mein dobara parha jata hai, is liye kuch nahi bhoolega.

| Phase | Kya banega |
|---|---|
| 0 | Repo skeleton, CONVENTIONS.md, CI checks |
| 1 | AWS Foundation (backend, IAM, VPC, SG, Billing) |
| 2 | AWS Compute + Networking |
| 3 | AWS Storage, Database, Messaging |
| 4 | AWS Security, Monitoring, CI/CD, Bedrock |
| 5 | Azure Foundation + Compute |
| 6 | Azure Networking, Storage, Database, Security, Monitoring, DevOps CI/CD |
| 7 | Ansible |
| 8 | Prometheus + Grafana monitoring stack |
| 9 | Final review + root README |

---

## Phase 0 — Repo Skeleton & Standards

```text
You are building "devops-toolkit": a production-grade, reusable library of Infrastructure-as-Code templates that a DevOps engineer can copy one folder from and run immediately. Quality bar: what a senior DevOps engineer at an international company would publish on GitHub as a portfolio piece.

This is Phase 0. Do ONLY the following, then stop and report.

1. Create this top-level structure (empty category folders get a .gitkeep):

devops-toolkit/
├── terraform/
│   ├── aws/
│   │   ├── 00-backend/
│   │   ├── foundation/  compute/  networking/  storage/  database/
│   │   ├── messaging/   security/ monitoring/  cicd/     ai/
│   └── azure/
│       ├── 00-backend/
│       ├── foundation/  compute/  networking/  storage/  database/
│       ├── security/    messaging/ monitoring/ cicd/
├── ansible/
├── monitoring/
├── docs/
└── .github/workflows/

2. Write CONVENTIONS.md at the repo root. Every later phase will read it first. It must define:

TERRAFORM RULES
- Each service folder is SELF-CONTAINED and independently runnable: `cd` into it, `terraform init && terraform apply` works with no other folder. No shared local modules.
- Dependencies on other services (e.g. vpc_id, subnet_ids) come in as input variables. The README shows how to get them from the other folder's outputs (`terraform output`).
- Required files in every service folder:
  versions.tf (terraform >= 1.10, provider pinned with ~>), providers.tf, main.tf (split into extra files like iam.tf if large), variables.tf (every variable has type + description + validation where sensible), outputs.tf (every output has a description), terraform.tfvars.example, backend.tf.example, README.md.
- Use the latest stable major versions: AWS provider ~> 6.x, azurerm ~> 5.x. Check the Terraform Registry for current versions.
- AWS: use provider `default_tags` with Project, Environment, Owner, ManagedBy="Terraform". Azure: a local `common_tags` map applied to every resource.
- Naming: "${var.project}-${var.environment}-<resource>" (Azure: follow CAF abbreviations, e.g. rg-, vnet-, kv-).
- Default region: AWS us-east-1, Azure eastus (both variables).
- COST SAFETY: defaults are always the cheapest working option (t3.micro / Standard_B2ats_v2, single AZ where possible, NAT Gateway / expensive features behind enable_* booleans defaulting to false). deletion_protection and similar are variables.
- SECURITY: no hardcoded secrets or account IDs; encryption at rest on by default; least-privilege IAM; no 0.0.0.0/0 ingress except 80/443 on load balancers; SSH CIDR is a required variable; passwords generated with random_password and stored in Secrets Manager / Key Vault.
- Real `terraform.tfvars` and state files are never committed.

README TEMPLATE (every service folder)
Sections in this order: What this creates · Architecture (short Mermaid diagram) · Prerequisites · Inputs (table) · Outputs (table) · Usage (copy-paste commands) · Estimated monthly cost (USD, with "check the AWS/Azure pricing calculator" note) · Destroy (`terraform destroy` + any manual cleanup) · Security notes · Common errors & fixes.

VALIDATION (run at the end of every phase, for every folder touched)
terraform fmt -recursive, terraform init -backend=false, terraform validate, tflint (if installed). Fix every error before finishing. Never run terraform apply.

GIT
One commit per phase, conventional commit message, e.g. "feat(aws): phase 1 foundation services".

3. Create .gitignore (Terraform state, .terraform/, *.tfvars except *.tfvars.example, crash logs, .env, Ansible retry files, vault password files, Python venv, .DS_Store).

4. Create .pre-commit-config.yaml with: terraform_fmt, terraform_validate, terraform_tflint, terraform_docs, checkov, ansible-lint, trailing-whitespace, end-of-file-fixer, detect-private-key.

5. Create .tflint.hcl with the aws and azurerm rulesets enabled.

6. Create .github/workflows/terraform-ci.yml: on pull_request and push to main, finds every folder containing versions.tf and runs fmt -check, init -backend=false, validate and tflint on each (matrix or loop). It must NEVER run plan or apply. Also create ansible-ci.yml running ansible-lint on ansible/.

7. Create a placeholder README.md at the root (title, one-line description, "Index coming in final phase").

8. Check which tools are installed in this WSL environment (terraform, tflint, ansible, ansible-lint, docker, docker compose, aws cli, az cli, pre-commit, checkov). Print a table of installed/missing with the install command for each missing one (Ubuntu). Do not install anything yourself.

9. git add + commit. Report what was created.
```

---

## Phase 1 — AWS Foundation

```text
Read CONVENTIONS.md first and follow it strictly. This is Phase 1: AWS foundation. Build these self-contained folders:

terraform/aws/00-backend/
- S3 bucket for remote state: versioning, SSE-KMS (or SSE-S3 via variable), block all public access, bucket policy denying non-TLS, lifecycle for old versions.
- Use S3 native state locking (use_lockfile = true, Terraform >= 1.10). Also include an OPTIONAL DynamoDB lock table behind var.create_dynamodb_lock_table (default false) for older Terraform versions.
- This folder itself uses local state. The README explains the bootstrap order and gives the backend.tf snippet every other folder should use.

terraform/aws/foundation/iam/
- IAM groups (admins, developers, read-only) with managed policies; optional users with console + MFA-enforcing policy; account password policy.
- A reusable EC2 instance role + instance profile (SSM core).
- GitHub Actions OIDC provider + role, restricted by var.github_org / var.github_repo / branch.
- Example customer-managed least-privilege policy built with aws_iam_policy_document.

terraform/aws/foundation/vpc/
- VPC, public + private + database subnets across var.az_count AZs (default 2), IGW, route tables.
- NAT Gateway behind var.enable_nat_gateway (default false) with var.single_nat_gateway.
- VPC Flow Logs to CloudWatch (toggle), S3 gateway endpoint, optional interface endpoints (SSM, ECR) via variable list.
- Outputs every ID other folders need.

terraform/aws/foundation/security-groups/
- Takes vpc_id. Creates common SGs: alb (80/443 from internet), web/app (from ALB SG only), ssh/bastion (from var.ssh_allowed_cidrs), database (from app SG only, port by engine), redis, efs.
- Use aws_vpc_security_group_ingress_rule / egress_rule resources (not inline rules).

terraform/aws/foundation/billing-budgets/
- AWS Budgets: monthly cost budget with email alerts at 50/80/100% actual and 100% forecasted; optional per-service budget (EC2) example.
- Cost Anomaly Detection monitor + subscription to email.
- Optional: enable Cost Allocation Tags for Project/Environment.
- README must say: "Run this FIRST in any new AWS account."

Finish with the CONVENTIONS.md validation steps for all 5 folders, fix all errors, commit, and report a short table: folder | resources created | validate status.
```

---

## Phase 2 — AWS Compute + Networking

```text
Read CONVENTIONS.md first and follow it strictly. This is Phase 2: AWS compute and networking. Each folder is self-contained, takes vpc_id / subnet_ids / security_group_ids as inputs.

terraform/aws/compute/ec2/
- Latest Ubuntu 24.04 AMI via data source (variable to switch to Amazon Linux 2023), instance in a public or private subnet, gp3 encrypted root volume, IMDSv2 required, instance profile with SSM, key pair from var.public_key_path (optional, SSM preferred), user_data template installing nginx as a demo, optional Elastic IP.

terraform/aws/compute/asg/
- Launch Template (IMDSv2, encrypted gp3, user_data) + Auto Scaling Group across private subnets, target tracking scaling policy (CPU 60%), optional attachment to an ALB target group ARN, instance refresh config, mixed instances / spot option behind a variable.

terraform/aws/compute/lambda/
- Python 3.12 function from a local src/ folder zipped with archive_file, execution role, CloudWatch log group with retention, optional VPC config, environment variables, optional Function URL, a sample handler.

terraform/aws/compute/ecs/
- ECS cluster (Fargate + Fargate Spot capacity providers, Container Insights toggle), task definition (sample nginx image, var for ECR image), service in private subnets, task + execution roles, CloudWatch logs, optional ALB attachment, service auto-scaling.

terraform/aws/compute/eks/
- EKS cluster (latest supported Kubernetes version variable), managed node group (t3.medium default, min/desired/max variables), access entries (not aws-auth ConfigMap), core add-ons (vpc-cni, coredns, kube-proxy, eks-pod-identity-agent, aws-ebs-csi-driver), OIDC/Pod Identity, KMS secrets encryption, control plane logging.
- README: clear cost warning (~$73/month control plane + nodes) and the aws eks update-kubeconfig command.

terraform/aws/networking/alb/
- Application Load Balancer, target group with health checks, HTTP listener redirecting to HTTPS when var.certificate_arn is set (HTTP-only otherwise), access logs to S3 toggle, optional listener rules example.

terraform/aws/networking/nlb/
- Network Load Balancer, TCP target group, listener, cross-zone toggle.

terraform/aws/networking/route53/
- Public hosted zone (or use existing via data source), A/ALIAS records to an ALB or CloudFront, CNAME example, health check example.

terraform/aws/networking/acm/
- Certificate with DNS validation through Route 53 (zone_id input), SANs variable, aws_acm_certificate_validation. Note: CloudFront certs must be in us-east-1.

terraform/aws/networking/cloudfront/
- Distribution in front of a private S3 bucket using Origin Access Control (not OAI), optional custom domain + ACM cert, default security headers response policy, managed cache policies, optional WAF web ACL ARN.

terraform/aws/networking/api-gateway/
- HTTP API (API Gateway v2) with Lambda proxy integration (lambda ARN input), stage with access logs, throttling, CORS, optional custom domain.

Finish with the validation steps for all 11 folders, fix all errors, commit, and report the status table.
```

---

## Phase 3 — AWS Storage, Database, Messaging

```text
Read CONVENTIONS.md first and follow it strictly. This is Phase 3. Each folder is self-contained.

terraform/aws/storage/s3/
- Private bucket: block public access, versioning, SSE (KMS optional), TLS-only bucket policy, lifecycle rules (IA after 30d, Glacier after 90d, all variables), optional static website variant, optional replication note in README.

terraform/aws/storage/ebs/
- Standalone gp3 encrypted volume with IOPS/throughput variables, optional attachment to an instance_id, snapshot via Data Lifecycle Manager policy.

terraform/aws/storage/efs/
- Encrypted EFS, mount targets in each private subnet, access point, lifecycle to IA, backup policy toggle.

terraform/aws/storage/ecr/
- Repositories from a list variable, scan on push, immutable tags toggle, lifecycle policy (keep last N images, expire untagged after N days), optional cross-account pull policy.

terraform/aws/database/rds/
- engine variable (postgres / mysql), db.t4g.micro default, DB subnet group, parameter group, storage encryption, Multi-AZ toggle (default false), automated backups, deletion_protection variable, performance insights toggle.
- Master password via manage_master_user_password = true (Secrets Manager managed). Not publicly accessible.

terraform/aws/database/dynamodb/
- Table with PAY_PER_REQUEST default, hash/range key variables, GSI example, PITR on, SSE, TTL attribute, optional streams.

terraform/aws/database/elasticache/
- Redis/Valkey replication group (engine variable), subnet group, encryption in transit + at rest, auth token from random_password stored in Secrets Manager, cache.t4g.micro default.

terraform/aws/messaging/sqs/
- Standard queue + DLQ with redrive policy, optional FIFO variant, SSE, queue policy allowing an SNS topic ARN (optional).

terraform/aws/messaging/sns/
- Topic (KMS optional), email + SQS + Lambda subscription examples via variables, topic policy.

terraform/aws/messaging/eventbridge/
- Custom event bus, rule with event pattern example, scheduled rule (EventBridge Scheduler) example, targets (Lambda / SQS / SNS ARNs as inputs), DLQ for targets, archive toggle.

Finish with the validation steps for all 10 folders, fix all errors, commit, and report the status table.
```

---

## Phase 4 — AWS Security, Monitoring, CI/CD, AI

```text
Read CONVENTIONS.md first and follow it strictly. This is Phase 4. Each folder is self-contained.

terraform/aws/security/kms/
- Customer-managed key with rotation, alias, key policy (admin + usage principals as variables).

terraform/aws/security/secrets-manager/
- Secret with generated password (random_password), optional rotation Lambda ARN input, resource policy example, recovery window variable.

terraform/aws/security/ssm-parameter-store/
- String, StringList and SecureString parameters from a map variable, hierarchy /project/env/key, KMS key input.

terraform/aws/security/waf/
- WAFv2 web ACL (REGIONAL or CLOUDFRONT variable) with AWS managed rule groups (Common, KnownBadInputs, SQLi, IP reputation), rate-based rule, logging to CloudWatch, association with an ALB/API Gateway ARN.

terraform/aws/security/cloudtrail/
- Multi-region trail, encrypted S3 bucket with correct bucket policy, log file validation, CloudWatch Logs integration, optional data events for S3.

terraform/aws/monitoring/cloudwatch/
- Log groups with retention + KMS, metric alarms (EC2 CPU, ALB 5xx, RDS free storage) driven by variables, alarm actions to an SNS topic, a dashboard (jsonencode), metric filter + alarm example, composite alarm example.

terraform/aws/monitoring/user-notifications/
- AWS User Notifications: notification hub (region), notification configuration, event rule (e.g. CloudWatch alarm state change), email contact channel. Use the aws_notifications_* / aws_notificationscontacts_* resources from the AWS provider (check the registry for exact names). README explains the email confirmation step.

terraform/aws/cicd/codebuild/
- CodeBuild project (Linux standard image, privileged for Docker), service role, logs, sample buildspec.yml that builds a Docker image and pushes to an ECR repo URL input, optional S3 cache.

terraform/aws/cicd/codedeploy/
- CodeDeploy application + deployment groups for both EC2/ASG (in-place) and ECS (blue/green with ALB listener + two target groups as inputs), service role, auto-rollback on failure, sample appspec.yml files for EC2 and ECS.

terraform/aws/cicd/codepipeline/
- Pipeline (V2) with stages: Source (GitHub via aws_codestarconnections_connection, repo + branch variables) → Build (CodeBuild project name input) → optional Manual Approval → Deploy (ECS standard, CodeDeploy, or EC2 via variable). Encrypted artifact bucket, pipeline role.
- README explains that the GitHub connection must be approved once in the AWS console.

terraform/aws/ai/bedrock/
- IAM role/policy allowing bedrock:InvokeModel on a list of model IDs (variable), Bedrock guardrail (content filters, denied topics, PII masking examples) + guardrail version, model invocation logging configuration to S3 + CloudWatch, a sample Python script (scripts/invoke.py, boto3) that calls a model with the guardrail.
- README: explain model availability per region and that the account may need to accept model terms in the console.

Then create terraform/aws/README.md: an index table of ALL AWS folders (category | service | path | what it creates | rough cost | depends on) plus a recommended apply order (00-backend → billing-budgets → iam → vpc → security-groups → ...).

Finish with the validation steps for all folders in this phase, fix all errors, commit, and report the status table.
```

---

## Phase 5 — Azure Foundation + Compute

```text
Read CONVENTIONS.md first and follow it strictly. This is Phase 5: Azure foundation and compute. Use azurerm ~> 5.x (current major) and azuread ~> 3.x. azurerm 5.x rules:
- subscription_id is not needed for `terraform validate` but is required for plan/apply. Take it from var.subscription_id (default null), which falls back to the ARM_SUBSCRIPTION_ID env var or the az CLI default subscription; document this in every README.
- 5.x no longer registers Azure Resource Providers automatically (resource_provider_registrations defaults to "none", skip_provider_registration was removed). Each folder sets `resource_providers_to_register` from a variable pre-filled with exactly the providers it needs (e.g. Microsoft.ContainerService for AKS, Microsoft.App for Container Apps). The README lists them with the `az provider register --namespace <ns>` alternative for users without register permission.
- enhanced_validation now lives inside the features block and is off by default; leave it off.
- Never use resources or attributes removed in 5.0. Check the azurerm 5.0 upgrade guide and the 5.x resource docs on the Terraform Registry.
Each folder is self-contained and takes resource_group_name / subnet_id etc. as inputs, OR creates its own resource group when var.create_resource_group = true.

terraform/azure/00-backend/
- Resource group, Storage Account (TLS 1.2, no public blob access, versioning, soft delete), container "tfstate" (azurerm_storage_container with storage_account_id: storage_account_name was removed in 5.0). README shows the azurerm backend block and the az login steps.

terraform/azure/foundation/resource-group/
- Resource group(s) from a map variable, optional CanNotDelete management lock.

terraform/azure/foundation/rbac-identity/
- User-assigned managed identity, role assignments from a list variable (scope, role name, principal), custom role definition example, GitHub Actions federated identity credential (OIDC) on an Entra app registration (azuread provider). If a federated credential is also added to the managed identity (azurerm_federated_identity_credential), use user_assigned_identity_id (parent_id was removed in 5.0).

terraform/azure/foundation/vnet/
- VNet, subnets from a map (app, data, aks, AzureBastionSubnet, AppGatewaySubnet), optional NAT Gateway toggle, service endpoints / delegations as variables. Service endpoints use the `service_endpoint` block (the `service_endpoints` list was removed in 5.0).

terraform/azure/foundation/nsg/
- NSGs with rules from variables (web 80/443, ssh from var.ssh_allowed_cidrs, deny-all inbound defaults), subnet associations.

terraform/azure/compute/virtual-machine/
- Ubuntu 24.04 Linux VM (Standard_B2ats_v2 default), NIC, optional public IP, SSH key auth only (password disabled), managed disk encryption, cloud-init custom_data installing nginx, system-assigned identity, boot diagnostics.

terraform/azure/compute/vmss/
- Linux VM Scale Set (Uniform or Flexible variable), autoscale settings on CPU, optional Load Balancer backend pool attachment, rolling upgrade policy. Use the 5.x attribute names (automatic_os_upgrade_enabled, automatic_rollback_enabled, accelerated_networking_enabled, ip_forwarding_enabled).

terraform/azure/compute/app-service/
- Linux Service Plan (azurerm_service_plan, B1 default) + Linux Web App (azurerm_linux_web_app, runtime stack variable or container image), HTTPS only, managed identity, app settings, optional Key Vault references, staging slot toggle. The legacy azurerm_app_service* resources were removed in 5.0.

terraform/azure/compute/function-app/
- Storage account, Flex Consumption (azurerm_function_app_flex_consumption) or Consumption plan (azurerm_linux_function_app) via variable, Python runtime, Application Insights, managed identity. azurerm_function_app was removed in 5.0.

terraform/azure/compute/aks/
- AKS cluster (latest supported version variable), system node pool (Standard_B2als_v2 default), optional user node pool, Azure CNI Overlay, managed identity, workload identity + OIDC issuer (default true in 5.x; set it explicitly), Azure RBAC for Kubernetes, Container Insights to a Log Analytics workspace ID input, AcrPull role assignment for an ACR ID input. The node_provisioning_profile block is required in 5.x.
- README: cost warning and the az aks get-credentials command.

terraform/azure/compute/container-apps/
- Container Apps environment (Log Analytics: in 5.x set logs_destination = "log-analytics", otherwise log_analytics_workspace_id cannot be used), container app with sample image, ingress, scale rules, managed identity, optional ACR pull.

Finish with the validation steps for all 11 folders, fix all errors, commit, and report the status table.
```

---

## Phase 6 — Azure Networking, Storage, Database, Security, Monitoring, CI/CD

```text
Read CONVENTIONS.md first and follow it strictly. This is Phase 6. Each folder is self-contained. Same azurerm ~> 5.x rules as Phase 5: subscription_id from var.subscription_id / ARM_SUBSCRIPTION_ID / az CLI, `resource_providers_to_register` with only the providers each folder needs (listed in its README), and no resources or attributes removed in 5.0 (check the azurerm 5.0 upgrade guide).

terraform/azure/networking/load-balancer/
- Standard Load Balancer, public IP, backend pool, health probe, LB rule, optional inbound NAT rule for SSH. Use floating_ip_enabled / tcp_reset_enabled (the enable_* names were removed in 5.0).

terraform/azure/networking/application-gateway/
- Application Gateway v2 (WAF_v2 tier toggle), autoscale min/max, HTTP listener, optional HTTPS listener with a Key Vault certificate, backend pool, health probe, WAF policy. Use http2_enabled (enable_http2 was removed in 5.0). Cost warning in README.

terraform/azure/networking/front-door/
- Azure Front Door Standard profile, endpoint, origin group + origin (hostname input), route, optional custom domain (tls.minimum_version, not the removed tls.minimum_tls_version), optional WAF policy (Premium note).

terraform/azure/networking/dns-zone/
- Public DNS zone, A / CNAME / TXT records from map variables, optional Private DNS zone linked to a VNet. In 5.x the private DNS records and the VNet link take private_dns_zone_id (zone_name / private_dns_zone_name / resource_group_name were removed).

terraform/azure/networking/bastion/
- Azure Bastion (Basic/Standard/Developer SKU variable) in AzureBastionSubnet with public IP.

terraform/azure/storage/storage-account/
- StorageV2 account, TLS 1.2, public access disabled, blob versioning + soft delete, containers from a list (azurerm_storage_container with storage_account_id), lifecycle management policy, optional private endpoint. In 5.x the static_website and queue_properties blocks were removed (separate resources now) and allow_nested_items_to_be_public defaults to false.

terraform/azure/storage/acr/
- Azure Container Registry (Basic default), admin disabled, optional geo-replication (Premium; global_endpoint_routing_enabled is required in each georeplications block in 5.x), retention policy note, AcrPull/AcrPush role assignments from variables. Note: in 5.x the encryption block is only for customer-managed keys and is empty by default; Azure still encrypts at rest with platform-managed keys.

terraform/azure/database/azure-sql/
- SQL Server (minimum_tls_version "1.2") with Entra ID admin + generated SQL admin password stored in Key Vault (key_vault_id input, optional), database (Basic / serverless General Purpose variable), firewall rules, TDE, auditing toggle (auditing uses blob_storage_endpoint: storage_endpoint was removed in 5.0).

terraform/azure/database/postgresql-flexible/
- PostgreSQL Flexible Server (B_Standard_B1ms default), version variable, public access with firewall OR private VNet integration (variable), backup retention, HA toggle, generated password.

terraform/azure/database/cosmos-db/
- Cosmos DB account (NoSQL API, serverless capacity default, minimal_tls_version "Tls12", local_authentication_enabled variable: local_authentication_disabled was removed in 5.0), database + container with partition key, consistency level variable, backup policy.

terraform/azure/database/redis-cache/
- Azure Cache for Redis (azurerm_redis_cache, Basic C0 default), TLS 1.2 only, non-SSL port disabled. README notes Azure Managed Redis (azurerm_managed_redis) as the newer option.

terraform/azure/security/key-vault/
- Key Vault with RBAC authorization (rbac_authorization_enabled = true: required in 5.x, enable_rbac_authorization was removed), purge protection toggle, soft delete, network ACLs, role assignments, example secret, optional private endpoint.

terraform/azure/messaging/service-bus/
- Service Bus namespace (Standard default, minimum_tls_version "1.2"), queues and topics + subscriptions from variables, authorization rules (least privilege).

terraform/azure/monitoring/log-analytics-monitor/
- Log Analytics workspace (retention variable), Application Insights (workspace-based), action group (email), metric alerts (VM CPU, App Service 5xx), activity log alert example, diagnostic setting example for a resource ID input (enabled_log / enabled_metric blocks: the metric and retention_policy blocks were removed in 5.0).

terraform/azure/cicd/azure-devops/
- Use the microsoft/azuredevops provider: project, Git repo (or GitHub service connection), Azure Resource Manager service connection using workload identity federation, variable group, build definition pointing to azure-pipelines.yml.
- Include sample pipelines: pipelines/azure-pipelines-ci.yml (build + test + docker push to ACR) and pipelines/azure-pipelines-cd.yml (multi-stage deploy to App Service and AKS with environments + approvals).
- README explains creating the Azure DevOps organization and PAT (passed via env var AZDO_PERSONAL_ACCESS_TOKEN, never committed).

Then create terraform/azure/README.md: an index table of ALL Azure folders (category | service | path | what it creates | rough cost | depends on) plus a recommended apply order.

Finish with the validation steps for all folders in this phase, fix all errors, commit, and report the status table.
```

---

## Phase 7 — Ansible

```text
Read CONVENTIONS.md first. This is Phase 7: build ansible/ as a production-grade, reusable Ansible project. Also add an "ANSIBLE RULES" section to CONVENTIONS.md describing the standards below.

Standards: ansible-core 2.17+, FQCN module names everywhere (ansible.builtin.apt, not apt), idempotent tasks, handlers for restarts, every role variable defined in defaults/main.yml with comments, tags on every role, check-mode friendly, targets Ubuntu 22.04/24.04 (Debian family; fail clearly on others), passes ansible-lint (production profile).

Structure:
ansible/
├── ansible.cfg            (inventory path, roles_path, SSH pipelining, yaml callback, host_key_checking via env)
├── requirements.yml       (amazon.aws, azure.azcollection, community.general, community.docker, ansible.posix, kubernetes.core)
├── inventories/
│   ├── dev/  hosts.yml + group_vars/all.yml + group_vars/all/vault.yml.example
│   ├── prod/ same
│   ├── aws_ec2.yml        (dynamic inventory: amazon.aws.aws_ec2, groups by tags Role/Environment)
│   └── azure_rm.yml       (dynamic inventory: azure.azcollection.azure_rm, keyed_groups by tags)
├── roles/                 (each created with the full ansible-galaxy layout + README.md + meta/main.yml + molecule/default for docker-based testing)
│   common, users, ssh-hardening, firewall (ufw), fail2ban, docker, nginx, certbot,
│   jenkins, kubernetes (kubeadm: control-plane + worker modes, containerd),
│   mysql, postgresql, node-exporter, prometheus, grafana, nodejs, python, swap, timezone-ntp
├── playbooks/
│   one playbook per role (e.g. docker.yml), plus:
│   site.yml (full stack by host group), bootstrap.yml (common + users + ssh-hardening + firewall),
│   k8s-cluster.yml (control plane then workers, join token passed between plays),
│   monitoring.yml (node-exporter on all, prometheus + grafana on monitoring group),
│   update-servers.yml (rolling apt upgrade, serial: 1, reboot if required)
├── group_vars / host_vars examples
├── Makefile               (install, lint, ping, bootstrap, site, check targets)
└── README.md              (setup, how to use static vs dynamic inventory with the Terraform EC2/Azure VM folders, ansible-vault usage, how to run one role, table of all roles with their key variables)

Secrets only via ansible-vault (vault.yml.example with placeholders; real vault files gitignored). Never put passwords in plain vars.

Validation: run ansible-lint and `ansible-playbook --syntax-check` on every playbook (install collections from requirements.yml first if needed). Fix all errors. Commit. Report a status table: role | what it does | lint status.
```

---

## Phase 8 — Prometheus + Grafana Monitoring Stack

```text
Read CONVENTIONS.md first. This is Phase 8: build monitoring/ as a production-grade observability stack. Add a "MONITORING RULES" section to CONVENTIONS.md.

Structure:
monitoring/
├── docker-compose/
│   ├── docker-compose.yml   (pinned image versions, healthchecks, named volumes, restart policies, one internal network)
│   │   services: prometheus, alertmanager, grafana, node-exporter, cadvisor, blackbox-exporter, loki, alloy
│   │   (use Grafana Alloy for log collection — Promtail is deprecated)
│   ├── .env.example         (Grafana admin password, SMTP / Slack webhook placeholders)
│   ├── prometheus/
│   │   prometheus.yml (scrape: self, node-exporter, cadvisor, blackbox http probes, file_sd for extra targets, optional EC2 SD + Azure SD examples commented),
│   │   rules/ node-alerts.yml (InstanceDown, HighCPU, HighMemory, DiskWillFillIn4h, HighLoad),
│   │          container-alerts.yml, blackbox-alerts.yml (EndpointDown, SSLCertExpiringSoon), recording-rules.yml
│   ├── alertmanager/alertmanager.yml (route tree by severity, Slack + email receivers using placeholders, inhibit rules)
│   ├── blackbox/blackbox.yml (http_2xx, tcp_connect, icmp modules)
│   ├── loki/ config, alloy/ config.alloy (docker + system logs → Loki)
│   └── grafana/provisioning/
│       datasources/ (Prometheus, Loki, Alertmanager)
│       dashboards/  dashboard provider + JSON dashboards: Node Exporter Full, Docker/cAdvisor, Blackbox, Loki logs explorer, a custom "Infrastructure Overview" (written by you, valid JSON)
├── kubernetes/
│   ├── kube-prometheus-stack/ values.yaml (Grafana ingress toggle, persistence, retention, Alertmanager config, extra PrometheusRules), install.sh (helm repo add + upgrade --install, namespace monitoring)
│   ├── loki/ values.yaml (single-binary/monolithic mode for small clusters) + install.sh
│   ├── alloy/ values.yaml (pod logs → Loki) + install.sh
│   └── examples/ ServiceMonitor and PrometheusRule for a sample app
├── exporters/ README showing how to add mysql-exporter, postgres-exporter, redis-exporter, nginx-exporter (compose snippets + scrape configs)
└── README.md (architecture Mermaid diagram, quick start `cp .env.example .env && docker compose up -d`, URLs + ports table, how to add a new target, how to add alerts, how to connect to the Ansible node-exporter role and the Terraform EC2/VM folders, security notes: change default passwords, don't expose 9090/9093 publicly)

Validation: `docker compose config` (if docker is available), `promtool check config` and `promtool check rules` (run via the prom/prometheus docker image if promtool is not installed), `amtool check-config`, validate all dashboard JSON with `python3 -m json.tool`, `helm lint`/`helm template` on values if helm is installed. Fix everything. Commit. Report a status table.
```

---

## Phase 9 — Final Review + Root README

```text
Read CONVENTIONS.md. This is the final phase: review and polish the whole repo.

1. Audit every Terraform folder against CONVENTIONS.md: required files present, every variable has type + description, every output has a description, README has all required sections, default_tags/common_tags used, no hardcoded secrets/IDs/regions outside variables. Fix gaps. Print a checklist table of folders that needed fixes.
2. Run the full validation across ALL Terraform folders (fmt, init -backend=false, validate, tflint) and the Ansible + monitoring checks. Run checkov on terraform/ if installed and fix HIGH findings or document why they are acceptable (e.g. cost-saving defaults).
3. Write the root README.md, professional enough for a GitHub portfolio:
   title + badges (Terraform CI, Ansible lint, license) · what this repo is · repo structure tree · index tables linking to every service folder (AWS, Azure, Ansible roles, monitoring) · quick start (prerequisites, credentials setup for AWS CLI / az login, run one service in 4 commands) · recommended apply order · cost warning section · how to contribute/add a new service (link to CONVENTIONS.md) · license (MIT).
4. Add docs/: getting-started.md (WSL Ubuntu setup: installing terraform, tflint, ansible, aws cli, az cli, docker), credentials-setup.md (AWS IAM user/SSO profiles, Azure service principal / az login, never commit keys), troubleshooting.md (common Terraform/Ansible/monitoring errors and fixes).
5. Add LICENSE (MIT) and CHANGELOG.md.
6. Commit "docs: final review and portfolio README". Print a final summary: total folders, total services per cloud, validation results.
```

---

## Phase ke baad git push (aap khud karein)

```bash
# GitHub par "devops-toolkit" naam ki nayi repo banayen, phir:
git remote add origin git@github.com:AbdullahSheikh8873/devops-toolkit.git
git branch -M main
git push -u origin main
```

## Zaroori yaad-dahaani

- Claude Code sirf `validate` karega, `apply` nahi. Real AWS/Azure par `apply` aap khud karenge, aur kaam khatam hote hi `terraform destroy` chalana hai.
- Naye AWS account mein sab se pehle `foundation/billing-budgets` apply karein taake bill ka alert aa jaye.
- EKS, AKS, NAT Gateway, Application Gateway, RDS Multi-AZ mehngi services hain. Inhein sirf practice ke waqt on rakhein.
