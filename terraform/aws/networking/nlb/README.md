# AWS — Network Load Balancer (`networking/nlb`)

A layer-4 Network Load Balancer with one TCP listener and target group. Use it for non-HTTP protocols, static IPs per AZ, millions of connections, or client IP preservation; use `networking/alb` for HTTP routing.

## What this creates

- **NLB** `<project>-<env>-nlb` (internet-facing by default) in `subnet_ids`, optional security groups (only settable at creation), cross-zone load balancing behind `enable_cross_zone_load_balancing` (off: it adds inter-AZ data charges on NLBs).
- **Target group** `<project>-<env>-nlb-tg`: TCP on port 80, `instance` targets by default (`ip` and `alb` supported), TCP health check (or HTTP/HTTPS with a path), client IP preservation, optional Proxy Protocol v2, 60 s deregistration delay.
- **Listener** on `listener_port` (80/TCP). `listener_protocol = "TLS"` terminates TLS on the NLB with an ACM certificate and a TLS 1.2+ policy.

## Architecture

```mermaid
flowchart LR
  client((Clients)) -->|TCP 80| nlb[NLB<br/>one IP per AZ]
  nlb --> l[Listener TCP / TLS] --> tg[Target group<br/>TCP health check]
  tg --> t1[EC2 / ASG instances]
  tg -.-> t2[ECS tasks ip / ALB]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with Elastic Load Balancing permissions.
- Apply first: `terraform/aws/foundation/vpc` (VPC + subnets).
- Targets must allow `target_port` from the clients (with `preserve_client_ip = true`) or from the NLB security group / private IPs. The app security group from `foundation/security-groups` only admits the ALB, so create a dedicated rule or security group for NLB traffic.
- For `listener_protocol = "TLS"`: a certificate from `terraform/aws/networking/acm` in the same region.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `subnet_ids` | Subnets of the NLB, one per AZ: public subnets for internet-facing, private for internal. From foundation/vpc: terraform output -json public_subnet_ids | `list(string)` | n/a | yes |
| `vpc_id` | VPC of the target group. From foundation/vpc: terraform output -raw vpc_id | `string` | n/a | yes |
| `certificate_arn` | ACM certificate ARN, required when listener_protocol = TLS. From networking/acm: terraform output -raw certificate_arn | `string` | `null` | no |
| `deregistration_delay` | Seconds to drain connections from a target before removing it (AWS default is 300). | `number` | `60` | no |
| `enable_cross_zone_load_balancing` | Spread traffic evenly over targets in all AZs. Off by default: NLB cross-zone traffic is billed as inter-AZ data transfer ($0.01/GB each way). | `bool` | `false` | no |
| `enable_deletion_protection` | Block deletion of the NLB. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `health_check` | Target health check. TCP checks the port is open; HTTP/HTTPS (set path) checks a URL. | `object({ protocol = optional(string, "TCP") port = optional(string, "traffic-port") path = optional(string) interval = optional(number, 30) healthy_threshold = optional(number, 3) unhealthy_threshold = optional(number, 3) })` | `{}` | no |
| `internal` | Internal NLB (private IPs only) instead of internet-facing. | `bool` | `false` | no |
| `listener_port` | Port the NLB listens on. | `number` | `80` | no |
| `listener_protocol` | Listener protocol: TCP (pass-through), TLS (terminate TLS on the NLB, needs certificate_arn), UDP or TCP_UDP. | `string` | `"TCP"` | no |
| `preserve_client_ip` | Targets see the original client IP (their security group must then allow the client CIDRs). False = they see the NLB private IP. | `bool` | `true` | no |
| `proxy_protocol_v2` | Send the client address in a Proxy Protocol v2 header (the target must understand it). | `bool` | `false` | no |
| `region` | AWS region to deploy the load balancer into. | `string` | `"us-east-1"` | no |
| `security_group_ids` | Security groups of the NLB. They can only be set when the NLB is created (empty = no security group: targets then see client traffic directly and must allow it). Recommended. | `list(string)` | `[]` | no |
| `ssl_policy` | TLS security policy of a TLS listener (TLS 1.2 and 1.3, forward-secret ciphers only). | `string` | `"ELBSecurityPolicy-TLS13-1-2-Res-2021-06"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `target_port` | Port the targets listen on. | `number` | `80` | no |
| `target_protocol` | Protocol to the targets: TCP, TLS, UDP or TCP_UDP (alb targets need TCP). | `string` | `"TCP"` | no |
| `target_type` | instance (EC2 / Auto Scaling groups), ip (ECS tasks, on-premises IPs) or alb (an Application Load Balancer behind the NLB). | `string` | `"instance"` | no |

## Outputs

| Name | Description |
|------|-------------|
| `endpoint` | host:port clients connect to. |
| `listener_arn` | Listener ARN. |
| `nlb_arn` | NLB ARN. |
| `nlb_arn_suffix` | NLB ARN suffix, the LoadBalancer dimension of CloudWatch metrics. |
| `nlb_dns_name` | DNS name of the NLB. Input alias target for networking/route53. |
| `nlb_zone_id` | Hosted zone ID of the NLB, for Route 53 alias records. |
| `target_group_arn` | Target group ARN. Input target_group_arns for compute/asg. |
| `target_group_name` | Target group name. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/networking/nlb
cp terraform.tfvars.example terraform.tfvars   # set project, owner, vpc_id, subnet_ids
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the inputs from the vpc folder:

```bash
cd ../../foundation/vpc && terraform output -raw vpc_id
terraform output -json public_subnet_ids
```

Register targets and test:

```bash
terraform output -raw target_group_arn   # -> compute/asg target_group_arns
nc -vz "$(terraform output -raw nlb_dns_name)" 80
aws elbv2 describe-target-health --target-group-arn "$(terraform output -raw target_group_arn)"
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| NLB hours ($0.0225/h) | on | $16.43 |
| NLCUs ($0.006 per NLCU-hour) | on | ~$1-5 for light traffic |
| Public IPv4 addresses (one per AZ, internet-facing) | on | $7.30 for 2 AZs |
| Cross-zone load balancing | off | $0.01/GB in each direction between AZs |
| **Total (defaults, light traffic)** | | **≈ $25-30** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroy the folders that register targets (e.g. `compute/asg`) first.
- If `enable_deletion_protection = true`, set it to `false` and apply first.

## Security notes

- Give the NLB a security group (`security_group_ids`) at creation: it cannot be added later, and without one the targets must allow client CIDRs directly.
- With `preserve_client_ip = true`, target security groups see the real client IPs; restrict them to the CIDRs that should connect.
- TCP pass-through keeps TLS end-to-end to the targets; `listener_protocol = "TLS"` terminates it on the NLB with a TLS 1.2+ policy instead.
- For production: `enable_deletion_protection = true`, at least 2 AZs, and `enable_cross_zone_load_balancing = true` if targets are not spread evenly.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Targets stay `unhealthy` | Target security group does not allow the health check / traffic from the NLB or clients | Allow `target_port` from the VPC CIDR (health checks) and the client CIDRs |
| `You cannot add security groups to a Network Load Balancer that was created without them` | Security groups added after creation | Recreate: `terraform apply -replace=aws_lb.this` with `security_group_ids` set |
| `certificate_arn is required when listener_protocol = TLS` | TLS listener without a certificate | Pass `certificate_arn` from `networking/acm` |
| `The target type alb requires protocol TCP` | `alb` targets with another protocol | Use `target_protocol = "TCP"` and a TCP listener |
| Uneven traffic across AZs | Cross-zone load balancing is off | `enable_cross_zone_load_balancing = true` (adds inter-AZ data charges) |
