# AWS — Common security groups (`foundation/security-groups`)

The standard tiered security groups for a VPC: ALB → app → data, plus a bastion. Every rule is a separate `aws_vpc_security_group_ingress_rule` / `egress_rule` resource and tiers reference each other by security group, not by CIDR.

## What this creates

| Security group | Ingress | Egress |
|---|---|---|
| `<project>-<env>-alb-sg` | 80, 443 from `alb_ingress_cidrs_ipv4` / `_ipv6` (internet by default) | `app_ports` to the app SG only |
| `<project>-<env>-app-sg` | `app_ports` from the ALB SG; 22 from the bastion SG (`allow_ssh_from_bastion`) | all to `app_egress_cidrs_ipv4` |
| `<project>-<env>-bastion-sg` | 22 from `ssh_allowed_cidrs` (required, `0.0.0.0/0` rejected) | all to `app_egress_cidrs_ipv4` |
| `<project>-<env>-database-sg` | engine port (5432 / 3306 / 1433 / 1521) from the app SG | none |
| `<project>-<env>-redis-sg` | 6379 from the app SG | none |
| `<project>-<env>-efs-sg` | 2049 (NFS) from the app SG | none |

Data-tier groups have no egress rules: security groups are stateful, so replies still flow.

## Architecture

```mermaid
flowchart LR
  inet((Internet)) -->|80/443| alb[alb-sg]
  admin((Your IP)) -->|22| bastion[bastion-sg]
  alb -->|app_ports| app[app-sg]
  bastion -->|22| app
  app -->|5432/3306| db[database-sg]
  app -->|6379| redis[redis-sg]
  app -->|2049| efs[efs-sg]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with EC2 security group permissions.
- A VPC: apply `terraform/aws/foundation/vpc` first (or use any existing VPC ID).
- Your public IP for `ssh_allowed_cidrs`: `curl -s https://checkip.amazonaws.com`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `ssh_allowed_cidrs` | CIDRs allowed to SSH to the bastion, e.g. your office/home IP as ["203.0.113.10/32"]. Required; 0.0.0.0/0 is rejected. | `list(string)` | n/a | yes |
| `vpc_id` | VPC to create the security groups in. From foundation/vpc: terraform output -raw vpc_id | `string` | n/a | yes |
| `alb_ingress_cidrs_ipv4` | IPv4 CIDRs allowed to reach the ALB on 80/443. Internet-facing by default. | `list(string)` | `["0.0.0.0/0"]` | no |
| `alb_ingress_cidrs_ipv6` | IPv6 CIDRs allowed to reach the ALB on 80/443 (only matters for dual-stack load balancers). | `list(string)` | `["::/0"]` | no |
| `allow_ssh_from_bastion` | Allow SSH (22) from the bastion security group to the app tier. | `bool` | `true` | no |
| `app_egress_cidrs_ipv4` | Destinations the app and bastion tiers may reach on any port (package updates, APIs). Narrow this for production. | `list(string)` | `["0.0.0.0/0"]` | no |
| `app_ports` | Ports the web/app tier listens on; only the ALB security group may reach them. | `list(number)` | `[80]` | no |
| `database_engine` | Database engine, used to pick the database port: postgres, mysql, mariadb, aurora-postgresql, aurora-mysql, sqlserver, oracle. | `string` | `"postgres"` | no |
| `database_port` | Override the database port (leave null to use the engine default). | `number` | `null` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `redis_port` | Port of the Redis/Valkey cache. | `number` | `6379` | no |
| `region` | AWS region of the VPC. | `string` | `"us-east-1"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `alb_security_group_id` | Security group for Application Load Balancers (80/443 from the internet). |
| `app_security_group_id` | Security group for the web/app tier (EC2, ASG, ECS tasks): reachable from the ALB only. |
| `bastion_security_group_id` | Security group for a bastion host (SSH from ssh_allowed_cidrs). |
| `database_port` | Database port opened on the database security group. |
| `database_security_group_id` | Security group for RDS/Aurora: database port from the app tier only. |
| `efs_security_group_id` | Security group for EFS mount targets: NFS from the app tier only. |
| `redis_security_group_id` | Security group for ElastiCache Redis/Valkey: cache port from the app tier only. |
| `security_group_ids` | All security group IDs keyed by tier (alb, app, bastion, database, redis, efs). |
<!-- END_TF_DOCS -->

## Usage

```bash
# 1. Get the VPC ID from the vpc folder
cd terraform/aws/foundation/vpc
terraform output -raw vpc_id

# 2. Configure and apply
cd ../security-groups
cp terraform.tfvars.example terraform.tfvars   # set vpc_id, ssh_allowed_cidrs, project, owner
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Or pass the VPC ID inline:

```bash
terraform apply -var "vpc_id=$(terraform -chdir=../vpc output -raw vpc_id)"
```

Use the outputs in other folders, e.g. `terraform output -raw app_security_group_id` for EC2/ASG/ECS and `terraform output -raw database_security_group_id` for RDS.

## Estimated monthly cost

| Item | Approx. USD / month |
|---|---|
| Security groups and rules | **$0** (free) |

Prices are estimates. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

Security groups attached to instances, ENIs, load balancers or databases cannot be deleted: destroy the folders that use them first (`DependencyViolation`). Rules that reference another group are removed automatically by Terraform before the groups.

## Security notes

- Only the ALB accepts traffic from the internet, and only on 80/443. Everything else is reachable from another security group or from `ssh_allowed_cidrs`.
- `ssh_allowed_cidrs` is required and refuses `0.0.0.0/0`. Better still: skip the bastion and use **SSM Session Manager** (instance role from `foundation/iam`), then set `allow_ssh_from_bastion = false`.
- App and bastion egress is open to `0.0.0.0/0` by default for package updates; restrict `app_egress_cidrs_ipv4` (e.g. to the VPC CIDR plus VPC endpoints) in production.
- Restrict `alb_ingress_cidrs_ipv4` for internal or staging load balancers.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `InvalidGroup.Duplicate` | A security group with the same name already exists in the VPC | Change `project`/`environment` or import the existing group |
| `DependencyViolation: resource sg-... has a dependent object` | The group is still attached to an ENI/instance/LB | Destroy the dependent folder first; check *EC2 > Network Interfaces* |
| `InvalidVpcID.NotFound` | Wrong `vpc_id` or wrong `region` | Use `terraform -chdir=../vpc output -raw vpc_id` and the same region |
| `Opening SSH to 0.0.0.0/0 is not allowed` | Validation on `ssh_allowed_cidrs` | Use your own IP with `/32` |
| Cannot SSH to the bastion | Your public IP changed | Update `ssh_allowed_cidrs` and apply |
