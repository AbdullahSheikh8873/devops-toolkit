# devops-toolkit

[![Terraform CI](https://github.com/AbdullahSheikh8873/devops-toolkit/actions/workflows/terraform-ci.yml/badge.svg?branch=main)](https://github.com/AbdullahSheikh8873/devops-toolkit/actions/workflows/terraform-ci.yml)
[![Ansible CI](https://github.com/AbdullahSheikh8873/devops-toolkit/actions/workflows/ansible-ci.yml/badge.svg?branch=main)](https://github.com/AbdullahSheikh8873/devops-toolkit/actions/workflows/ansible-ci.yml)
[![Monitoring CI](https://github.com/AbdullahSheikh8873/devops-toolkit/actions/workflows/monitoring-ci.yml/badge.svg?branch=main)](https://github.com/AbdullahSheikh8873/devops-toolkit/actions/workflows/monitoring-ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Infrastructure as Code templates for AWS and Azure, with Ansible roles to configure the servers and a Prometheus and
Grafana stack to monitor them. **Copy one folder, set a few values and run it.**

| Area | What is in it | Index |
|---|---|---|
| **Terraform: AWS** | 37 folders, from VPC and IAM to EKS, CodePipeline and Bedrock | [terraform/aws](terraform/aws/README.md) |
| **Terraform: Azure** | 26 folders, from VNet and RBAC to AKS, Front Door and Azure DevOps | [terraform/azure](terraform/azure/README.md) |
| **Ansible** | 19 roles and 24 playbooks for Ubuntu 22.04 and 24.04 | [ansible](ansible/README.md) |
| **Monitoring** | 8 containers, 5 dashboards and 18 alerts in Docker Compose, plus values for 3 Helm charts | [monitoring](monitoring/README.md) |

What every Terraform folder has in common:

- **Self-contained.** No shared modules and no hidden lookups. IDs from other folders are plain input variables.
- **Cheap by default.** NAT Gateways, Multi-AZ, WAF and premium SKUs are off until you turn them on.
- **Secure by default.** Encryption at rest, least-privilege access, no public databases, and no secrets in the code.
- **Documented.** Each README has a diagram, inputs, outputs, a monthly cost estimate, destroy steps and common errors.
- **Reproducible.** Provider versions are pinned, and lock files are committed for Linux, macOS and Windows.

## Contents

[Quick start](#quick-start) ·
[Repository structure](#repository-structure) ·
[Index](#index) ·
[Apply order](#recommended-apply-order) ·
[Cost warning](#cost-warning) ·
[How this repo is tested](#how-this-repo-is-tested) ·
[Contributing](#contributing)

## Quick start

Five minutes, once the tools are installed. New to this? [Getting started](docs/getting-started.md) sets up everything
on WSL Ubuntu, and [credentials setup](docs/credentials-setup.md) connects your AWS or Azure account.

```bash
git clone https://github.com/AbdullahSheikh8873/devops-toolkit.git
cd devops-toolkit
```

### Option 1: monitoring on your own machine (free, no cloud account)

Needs Docker with the Compose plugin.

```bash
cd monitoring/docker-compose
cp .env.example .env          # set GRAFANA_ADMIN_PASSWORD
docker compose up -d
```

Open <http://localhost:3000> and log in as `admin`. Remove everything, including the data, with
`docker compose down -v`.

### Option 2: an S3 bucket on AWS (a few cents)

Needs Terraform >= 1.10 and AWS credentials. Check them with `aws sts get-caller-identity`.

```bash
cd terraform/aws/storage/s3
cp terraform.tfvars.example terraform.tfvars     # set project and owner
terraform init
terraform plan -out tfplan                       # read it before you apply
terraform apply tfplan
```

Clean up with `terraform destroy`.

### Option 3: a resource group on Azure (free)

Needs Terraform >= 1.10 and the Azure CLI.

```bash
az login
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
cd terraform/azure/foundation/resource-group
cp terraform.tfvars.example terraform.tfvars     # set project and owner; remove the locked "data" group for a test
terraform init
terraform plan -out tfplan                       # read it before you apply
terraform apply tfplan
```

Clean up with `terraform destroy`. Every other Terraform folder works the same way.

## Repository structure

```text
devops-toolkit/
├── terraform/
│   ├── aws/                    # 37 folders: 00-backend + 36 services in 10 categories
│   │   └── <category>/<service>/
│   │       ├── versions.tf  providers.tf  main.tf  variables.tf  outputs.tf
│   │       ├── terraform.tfvars.example  backend.tf.example
│   │       ├── .terraform.lock.hcl
│   │       └── README.md
│   └── azure/                  # 26 folders: 00-backend + 25 services in 9 categories
├── ansible/
│   ├── inventories/            # dev, prod, and dynamic inventories for AWS and Azure
│   ├── playbooks/              # 24: one per role + site, bootstrap, k8s-cluster, monitoring, update-servers
│   └── roles/                  # 19, each with Molecule tests
├── monitoring/
│   ├── docker-compose/         # Prometheus, Alertmanager, Grafana, Loki, Alloy and exporters
│   ├── kubernetes/             # Helm values: kube-prometheus-stack, Loki, Alloy
│   ├── exporters/              # how to add MySQL, PostgreSQL, Redis and nginx
│   └── validate.sh
├── docs/                       # getting started, credentials, troubleshooting
├── scripts/tfdocs.py           # generates the Inputs and Outputs tables
├── .github/workflows/          # Terraform CI, Ansible CI, Monitoring CI
└── CONVENTIONS.md              # the standards that every folder follows
```

## Index

The area READMEs add what each item creates, its rough monthly cost and what it depends on.

### Terraform: AWS (37)

Details: [terraform/aws/README.md](terraform/aws/README.md)

| Category | Folders |
|---|---|
| Remote state | [00-backend](terraform/aws/00-backend/) |
| Foundation | [billing-budgets](terraform/aws/foundation/billing-budgets/) · [iam](terraform/aws/foundation/iam/) · [vpc](terraform/aws/foundation/vpc/) · [security-groups](terraform/aws/foundation/security-groups/) |
| Compute | [ec2](terraform/aws/compute/ec2/) · [asg](terraform/aws/compute/asg/) · [lambda](terraform/aws/compute/lambda/) · [ecs](terraform/aws/compute/ecs/) · [eks](terraform/aws/compute/eks/) |
| Networking | [alb](terraform/aws/networking/alb/) · [nlb](terraform/aws/networking/nlb/) · [route53](terraform/aws/networking/route53/) · [acm](terraform/aws/networking/acm/) · [cloudfront](terraform/aws/networking/cloudfront/) · [api-gateway](terraform/aws/networking/api-gateway/) |
| Storage | [s3](terraform/aws/storage/s3/) · [ebs](terraform/aws/storage/ebs/) · [efs](terraform/aws/storage/efs/) · [ecr](terraform/aws/storage/ecr/) |
| Database | [rds](terraform/aws/database/rds/) · [dynamodb](terraform/aws/database/dynamodb/) · [elasticache](terraform/aws/database/elasticache/) |
| Messaging | [sqs](terraform/aws/messaging/sqs/) · [sns](terraform/aws/messaging/sns/) · [eventbridge](terraform/aws/messaging/eventbridge/) |
| Security | [kms](terraform/aws/security/kms/) · [secrets-manager](terraform/aws/security/secrets-manager/) · [ssm-parameter-store](terraform/aws/security/ssm-parameter-store/) · [waf](terraform/aws/security/waf/) · [cloudtrail](terraform/aws/security/cloudtrail/) |
| Monitoring | [cloudwatch](terraform/aws/monitoring/cloudwatch/) · [user-notifications](terraform/aws/monitoring/user-notifications/) |
| CI/CD | [codebuild](terraform/aws/cicd/codebuild/) · [codedeploy](terraform/aws/cicd/codedeploy/) · [codepipeline](terraform/aws/cicd/codepipeline/) |
| AI | [bedrock](terraform/aws/ai/bedrock/) |

### Terraform: Azure (26)

Details: [terraform/azure/README.md](terraform/azure/README.md)

| Category | Folders |
|---|---|
| Remote state | [00-backend](terraform/azure/00-backend/) |
| Foundation | [resource-group](terraform/azure/foundation/resource-group/) · [vnet](terraform/azure/foundation/vnet/) · [nsg](terraform/azure/foundation/nsg/) · [rbac-identity](terraform/azure/foundation/rbac-identity/) |
| Compute | [virtual-machine](terraform/azure/compute/virtual-machine/) · [vmss](terraform/azure/compute/vmss/) · [app-service](terraform/azure/compute/app-service/) · [function-app](terraform/azure/compute/function-app/) · [container-apps](terraform/azure/compute/container-apps/) · [aks](terraform/azure/compute/aks/) |
| Networking | [load-balancer](terraform/azure/networking/load-balancer/) · [application-gateway](terraform/azure/networking/application-gateway/) · [front-door](terraform/azure/networking/front-door/) · [dns-zone](terraform/azure/networking/dns-zone/) · [bastion](terraform/azure/networking/bastion/) |
| Storage | [storage-account](terraform/azure/storage/storage-account/) · [acr](terraform/azure/storage/acr/) |
| Database | [azure-sql](terraform/azure/database/azure-sql/) · [postgresql-flexible](terraform/azure/database/postgresql-flexible/) · [cosmos-db](terraform/azure/database/cosmos-db/) · [redis-cache](terraform/azure/database/redis-cache/) |
| Security | [key-vault](terraform/azure/security/key-vault/) |
| Messaging | [service-bus](terraform/azure/messaging/service-bus/) |
| Monitoring | [log-analytics-monitor](terraform/azure/monitoring/log-analytics-monitor/) |
| CI/CD | [azure-devops](terraform/azure/cicd/azure-devops/) |

### Ansible (19 roles, 24 playbooks)

Details: [ansible/README.md](ansible/README.md)

| Group | Roles |
|---|---|
| Base and hardening | [common](ansible/roles/common/) · [users](ansible/roles/users/) · [ssh_hardening](ansible/roles/ssh_hardening/) · [firewall](ansible/roles/firewall/) · [fail2ban](ansible/roles/fail2ban/) · [timezone_ntp](ansible/roles/timezone_ntp/) · [swap](ansible/roles/swap/) |
| Web and runtimes | [nginx](ansible/roles/nginx/) · [certbot](ansible/roles/certbot/) · [nodejs](ansible/roles/nodejs/) · [python](ansible/roles/python/) |
| Databases | [mysql](ansible/roles/mysql/) · [postgresql](ansible/roles/postgresql/) |
| Containers and CI | [docker](ansible/roles/docker/) · [kubernetes](ansible/roles/kubernetes/) · [jenkins](ansible/roles/jenkins/) |
| Monitoring | [node_exporter](ansible/roles/node_exporter/) · [prometheus](ansible/roles/prometheus/) · [grafana](ansible/roles/grafana/) |

There is one playbook per role, plus `site`, `bootstrap`, `k8s-cluster`, `monitoring` and `update-servers`.

### Monitoring

Details: [monitoring/README.md](monitoring/README.md)

| Part | Contents |
|---|---|
| [docker-compose](monitoring/docker-compose/) | Prometheus, Alertmanager, Grafana, Loki, Alloy, node-exporter, cAdvisor, blackbox-exporter |
| [Dashboards](monitoring/docker-compose/grafana/provisioning/dashboards/) | Infrastructure overview, Node Exporter Full, Docker and cAdvisor, blackbox probes, Loki logs explorer |
| [Rules](monitoring/docker-compose/prometheus/rules/) | 18 alerts and 9 recording rules, with unit tests |
| [kubernetes](monitoring/kubernetes/) | Values and install scripts for kube-prometheus-stack, Loki and Alloy |
| [exporters](monitoring/exporters/) | Guide for the MySQL, PostgreSQL, Redis and nginx exporters |

## How the parts fit together

```mermaid
flowchart LR
  tf["Terraform<br/>network, servers, databases"] -->|"Role and Environment tags"| ans["Ansible<br/>configures the servers"]
  ans -->|"node_exporter :9100"| mon["Prometheus and Grafana<br/>metrics, logs, alerts"]
  tf -->|"EKS or AKS"| k8s["Helm charts<br/>monitoring in the cluster"]
```

- Ansible finds the servers that Terraform built through their cloud tags
  ([dynamic inventories](ansible/README.md#dynamic-with-the-terraform-folders)).
- Prometheus scrapes the servers that Ansible configured
  ([how to add them](monitoring/README.md#servers-managed-by-ansible)).

## Recommended apply order

| Step | AWS | Azure |
|---|---|---|
| 1. Budget alert | `foundation/billing-budgets` | Create a budget in the portal (**Cost Management > Budgets**); there is no folder for it |
| 2. Remote state | `00-backend` | `00-backend` |
| 3. Identity | `foundation/iam` | `foundation/resource-group`, `foundation/rbac-identity` |
| 4. Network | `foundation/vpc`, `foundation/security-groups` | `foundation/vnet`, `foundation/nsg` |
| 5. Keys, audit and logs | `security/kms`, `security/cloudtrail`, `messaging/sns` | `monitoring/log-analytics-monitor`, `security/key-vault` |
| 6. DNS and certificates | `networking/route53`, `networking/acm` | `networking/dns-zone` |
| 7. Data | `storage/*`, `database/*`, `security/secrets-manager` | `storage/*`, `database/*`, `messaging/service-bus` |
| 8. Compute and entry points | `networking/alb`, `security/waf`, `compute/*`, `networking/cloudfront` | `compute/*`, `networking/load-balancer`, `networking/application-gateway`, `networking/front-door` |
| 9. Alarms and CI/CD | `monitoring/*`, `cicd/*` | `monitoring/log-analytics-monitor` again, `cicd/azure-devops` |

You only need the steps that your service depends on. The complete order, with the reasons, is in the
[AWS](terraform/aws/README.md#recommended-apply-order) and [Azure](terraform/azure/README.md#recommended-apply-order)
indexes. **Destroy in reverse order.**

## Cost warning

> **These templates create real resources that cost real money.** Set a budget alert first, and run `terraform destroy`
> when you finish practising. You are responsible for your own cloud bill.

The expensive ones, with the default settings, in USD per month if left running:

| AWS | ≈ USD | Azure | ≈ USD |
|---|---|---|---|
| `compute/eks` (needs a NAT Gateway too) | 106 | `networking/application-gateway` | 185–195 |
| NAT Gateway in `foundation/vpc` (off by default) | 33 each | `networking/bastion` (Basic) | 143 |
| `networking/alb`, `networking/nlb` | 25–30 each | `compute/aks` | 55 |
| `database/rds` | 14.50 | NAT Gateway in `foundation/vnet` (off by default) | 36 |
| `security/waf` | 10–11 | `networking/front-door` | 35–40 |
| `database/elasticache` | 10 | `networking/load-balancer` | 22 |

These are estimates for us-east-1 and eastus with light use. Each folder's README has the breakdown. Check the
[AWS Pricing Calculator](https://calculator.aws/) or the
[Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) before you deploy.

A budget sends an alert. It does **not** stop resources or cap your bill.

## How this repo is tested

All checks are static or run in local containers. **Nothing here runs `terraform plan` or `terraform apply` against a
cloud account**, so test a folder in your own account before you rely on it.

| Check | What it proves | Pre-commit | CI |
|---|---|:---:|:---:|
| `terraform fmt`, `init -backend=false`, `validate` | All 63 folders are formatted, and correct against the provider schemas | ✅ | ✅ |
| [tflint](.tflint.hcl) with the AWS and Azure rulesets | No invalid instance types or undocumented variables | ✅ | ✅ |
| Checkov | No open security finding. Each accepted one has an inline `#checkov:skip` with a reason | ✅ | |
| `ansible-lint` (production profile, strict) and `--syntax-check` | Roles and playbooks follow the strictest profile | lint only | ✅ |
| Molecule | Each of the 19 roles runs on Ubuntu 22.04 and 24.04 containers: check mode, converge, idempotence, verify | | ✅ |
| `promtool`, `amtool` and the Loki, Alloy and blackbox checks | Configuration is valid for the pinned versions, and the alert unit tests pass | | ✅ |
| `helm lint` and `helm template` | The values work with the pinned chart versions | | ✅ |

The workflows are [Terraform CI](.github/workflows/terraform-ci.yml), [Ansible CI](.github/workflows/ansible-ci.yml) and
[Monitoring CI](.github/workflows/monitoring-ci.yml). They have no cloud credentials. Each one runs only when its part of
the repository changes.

Run the same checks locally:

```bash
# One Terraform folder
cd terraform/aws/storage/s3
terraform fmt -check && terraform init -backend=false && terraform validate
tflint --config "$(git rev-parse --show-toplevel)/.tflint.hcl"
checkov -d . --framework terraform --quiet --compact

# Ansible and monitoring, from the repository root
make -C ansible install lint
make -C ansible molecule ROLE=nginx
./monitoring/validate.sh
```

## Documentation

| Guide | What it covers |
|---|---|
| [Getting started](docs/getting-started.md) | Install every tool on WSL Ubuntu |
| [Credentials setup](docs/credentials-setup.md) | AWS SSO or IAM user, Azure login or service principal, and keeping keys out of Git |
| [Troubleshooting](docs/troubleshooting.md) | Common Terraform, AWS, Azure, Ansible, monitoring and WSL errors |
| [Conventions](CONVENTIONS.md) | Layout, naming, tags, security and cost rules |
| [Changelog](CHANGELOG.md) | What was added and when |

## Contributing

To add a service or a role:

1. Read [CONVENTIONS.md](CONVENTIONS.md). It lists the required files, the README template and the naming rules.
2. Copy the folder that is closest to what you need and change it.
3. Generate the README tables with `python3 scripts/tfdocs.py <folder>`, and commit the lock file for all three platforms.
4. Run the checks above, or `pre-commit run --all-files`.
5. Add the folder to the area index and to this README, and open a pull request with a
   [Conventional Commits](https://www.conventionalcommits.org/) title, such as `feat(aws): add networking/vpc-peering`.

Never commit credentials, state files or real `terraform.tfvars`. See
[credentials setup](docs/credentials-setup.md#never-commit-keys).

## License

[MIT](LICENSE). Community Grafana dashboards keep their own licence: see
[dashboards/README.md](monitoring/docker-compose/grafana/provisioning/dashboards/README.md).
