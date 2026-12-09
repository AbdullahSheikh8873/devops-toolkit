# AWS — VPC (`foundation/vpc`)

A three-tier VPC (public, private, isolated database subnets) across `az_count` Availability Zones, with cost-safe defaults: no NAT Gateway, no interface endpoints, free S3 gateway endpoint, and REJECT-only flow logs.

## What this creates

- **VPC** `<project>-<env>-vpc` (`10.0.0.0/16` default) with DNS support and hostnames, and the **default security group locked down** (no rules).
- Per AZ (2 by default): one **public**, one **private** and one **database** subnet. Default layout on a /16:

  | Tier | AZ a | AZ b | Internet access |
  |---|---|---|---|
  | public | 10.0.0.0/24 | 10.0.1.0/24 | Internet Gateway |
  | private | 10.0.10.0/24 | 10.0.11.0/24 | NAT Gateway (only when enabled) |
  | database | 10.0.20.0/24 | 10.0.21.0/24 | none (isolated) |

- **Internet Gateway**, a public route table, one private route table per AZ, one database route table.
- **RDS DB subnet group** over the database subnets (`create_database_subnet_group`).
- **NAT Gateway** behind `enable_nat_gateway` (default `false`): one shared (`single_nat_gateway = true`) or one per AZ.
- **VPC Flow Logs** to CloudWatch Logs (`/aws/vpc/<project>-<env>-vpc/flow-logs`, 14-day retention, REJECT traffic by default) with a scoped IAM role.
- **S3 gateway endpoint** (free) on all route tables.
- Optional **interface endpoints** (`interface_endpoints`, e.g. SSM, ECR, Logs) in the private subnets with an HTTPS-only security group.
- Subnet tags `kubernetes.io/role/elb` / `internal-elb` so EKS load balancers find the right subnets.

## Architecture

```mermaid
flowchart TB
  igw[Internet Gateway] --- pub
  subgraph vpc[VPC 10.0.0.0/16]
    subgraph pub[Public subnets x AZ]
      nat[NAT Gateway<br/>optional]
    end
    subgraph priv[Private subnets x AZ]
      app[EC2 / ECS / EKS]
    end
    subgraph db[Database subnets x AZ<br/>no internet route]
      rds[(RDS / ElastiCache)]
    end
    s3e[S3 gateway endpoint]
    ife[Interface endpoints<br/>optional]
  end
  app -->|0.0.0.0/0 if NAT on| nat --> igw
  app --> s3e
  app --> ife
  app --> rds
  vpc -. flow logs .-> cw[CloudWatch Logs]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with EC2/VPC, CloudWatch Logs and IAM role permissions.
- No other folder is required. Optional: remote state from `terraform/aws/00-backend`.
- Plan your CIDR so it does not overlap with networks you may peer or VPN with later.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `az_count` | Number of Availability Zones to spread subnets across (one public, private and database subnet per AZ). | `number` | `2` | no |
| `create_database_subnet_group` | Create an RDS DB subnet group from the database subnets (free; used by the database folders). | `bool` | `true` | no |
| `database_subnet_cidrs` | Explicit database subnet CIDRs, one per AZ. Empty = computed from netnum 20 upwards. | `list(string)` | `[]` | no |
| `enable_flow_logs` | Send VPC Flow Logs to CloudWatch Logs. | `bool` | `true` | no |
| `enable_nat_gateway` | Create NAT Gateway(s) so private subnets can reach the internet. ~$33/month each plus data processing. | `bool` | `false` | no |
| `enable_s3_gateway_endpoint` | Create the S3 gateway endpoint (free) on all route tables: S3 traffic stays on the AWS network and skips the NAT Gateway. | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `flow_logs_kms_key_arn` | Optional KMS key ARN to encrypt the flow log group (CloudWatch Logs encrypts with an AWS-owned key otherwise). The key policy must allow the logs service. | `string` | `null` | no |
| `flow_logs_retention_days` | CloudWatch Logs retention for flow logs, in days. | `number` | `14` | no |
| `flow_logs_traffic_type` | Traffic captured by flow logs: REJECT (cheapest, security-focused), ACCEPT or ALL. | `string` | `"REJECT"` | no |
| `interface_endpoints` | Interface endpoint service short names in the private subnets, e.g. ["ssm", "ssmmessages", "ec2messages", "ecr.api", "ecr.dkr", "logs"]. ~$7.30/month per endpoint per AZ. | `list(string)` | `[]` | no |
| `map_public_ip_on_launch` | Auto-assign public IPv4 addresses in public subnets. Off by default: AWS charges for every public IPv4, assign them explicitly where needed. | `bool` | `false` | no |
| `private_subnet_cidrs` | Explicit private (application) subnet CIDRs, one per AZ. Empty = computed from netnum 10 upwards. | `list(string)` | `[]` | no |
| `public_subnet_cidrs` | Explicit public subnet CIDRs, one per AZ. Empty = computed: cidrsubnet(vpc_cidr, subnet_newbits, 0..az_count-1). | `list(string)` | `[]` | no |
| `region` | AWS region to deploy the VPC into. | `string` | `"us-east-1"` | no |
| `single_nat_gateway` | Use one shared NAT Gateway (cheaper, single-AZ failure domain) instead of one per AZ (highly available). | `bool` | `true` | no |
| `subnet_newbits` | Bits added to the VPC prefix for each computed subnet (8 on a /16 gives /24 subnets). Ignored for tiers with explicit CIDR lists. | `number` | `8` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `vpc_cidr` | IPv4 CIDR block of the VPC. /16 to /20 recommended so the default /24 (or smaller) subnets fit. | `string` | `"10.0.0.0/16"` | no |

## Outputs

| Name | Description |
|------|-------------|
| `azs` | Availability Zones used, in subnet order. |
| `database_route_table_id` | Route table of the database subnets. |
| `database_subnet_cidrs` | Database subnet CIDR blocks. |
| `database_subnet_group_name` | RDS DB subnet group name (null when create_database_subnet_group = false). |
| `database_subnet_ids` | Isolated database subnet IDs (one per AZ, no internet route): RDS, ElastiCache. |
| `endpoints_security_group_id` | Security group of the interface endpoints (null when none are created). |
| `flow_log_group_name` | CloudWatch log group receiving VPC Flow Logs (null when disabled). |
| `interface_endpoint_ids` | Interface endpoint IDs keyed by service short name. |
| `internet_gateway_id` | Internet Gateway ID. |
| `nat_gateway_ids` | NAT Gateway IDs (empty when enable_nat_gateway = false). |
| `nat_public_ips` | Public IPs of the NAT Gateways: allow-list these at third parties for outbound traffic. |
| `private_route_table_ids` | Route tables of the private subnets (one per AZ). |
| `private_subnet_cidrs` | Private subnet CIDR blocks. |
| `private_subnet_ids` | Private (application) subnet IDs (one per AZ): EC2, ASG, ECS, EKS, Lambda in VPC. |
| `public_route_table_id` | Route table of the public subnets. |
| `public_subnet_cidrs` | Public subnet CIDR blocks. |
| `public_subnet_ids` | Public subnet IDs (one per AZ): load balancers, bastion, NAT Gateways. |
| `s3_gateway_endpoint_id` | S3 gateway endpoint ID (null when disabled). |
| `vpc_arn` | VPC ARN. |
| `vpc_cidr_block` | IPv4 CIDR block of the VPC. |
| `vpc_id` | VPC ID. Input `vpc_id` for security-groups, compute, database and other folders. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/foundation/vpc
cp terraform.tfvars.example terraform.tfvars   # set project and owner
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Pass the outputs to other folders:

```bash
terraform output -raw vpc_id                       # -> security-groups, compute, database ...
terraform output -json private_subnet_ids          # -> asg, ecs, eks, lambda
terraform output -json public_subnet_ids           # -> alb, nlb, bastion
terraform output -raw database_subnet_group_name   # -> rds
```

For example, in `../security-groups/terraform.tfvars`:

```hcl
vpc_id = "vpc-0123456789abcdef0"   # terraform output -raw vpc_id
```

Private instances without a NAT Gateway can still use **SSM Session Manager** if you add `interface_endpoints = ["ssm", "ssmmessages", "ec2messages"]` (cheaper than NAT for a single AZ, but more expensive across several AZs — compare in the table below).

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| VPC, subnets, route tables, IGW, S3 gateway endpoint, DB subnet group | on | **$0** |
| Flow logs (REJECT only, 14-day retention) | on | ~$0.50 per GB ingested; usually < $1 for a lab |
| NAT Gateway | off | $32.85 each + $0.045/GB processed + $3.65 public IPv4 |
| NAT Gateway per AZ (`single_nat_gateway = false`, 2 AZs) | off | ~$73 + data |
| Interface endpoint | off | $7.30 per endpoint per AZ + $0.01/GB (3 SSM endpoints x 2 AZs ≈ $44) |
| **Total (defaults)** | | **≈ $0–1** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroy every folder that uses this VPC first (compute, load balancers, databases, security groups). ENIs left by Lambda, EKS or load balancers block subnet and VPC deletion (`DependencyViolation`).
- The flow log group is deleted with its logs; export them first if you need them.

## Security notes

- Database subnets have **no route to the internet**, not even via NAT.
- The default security group has no rules, so nothing can accidentally use it.
- Public subnets do **not** auto-assign public IPs (`map_public_ip_on_launch = false`); give public IPs only to resources that need them.
- Flow logs capture rejected traffic by default; use `flow_logs_traffic_type = "ALL"` for full forensics (higher cost) and `flow_logs_kms_key_arn` for a customer-managed key.
- For production: `enable_nat_gateway = true`, `single_nat_gateway = false` (one NAT per AZ), `az_count = 3`, longer flow log retention.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `DependencyViolation` on destroy | ENIs/instances/load balancers still in the subnets | Destroy the dependent folders first; check *EC2 > Network Interfaces* for leftovers |
| `InvalidSubnet.Conflict` / `InvalidSubnet.Range` | Explicit subnet CIDRs overlap or are outside `vpc_cidr` | Fix the `*_subnet_cidrs` lists or leave them empty for computed ones |
| `The region has fewer available AZs than az_count` | Region has fewer AZs | Lower `az_count` |
| `AddressLimitExceeded` | Elastic IP quota (5 per region) reached when creating NAT Gateways | Release unused EIPs or request a quota increase |
| Private instances cannot reach the internet | NAT Gateway is off by default | `enable_nat_gateway = true`, or use VPC endpoints for AWS services |
