# AWS — Application Load Balancer (`networking/alb`)

An Application Load Balancer with one target group and health checks. Without a certificate it serves HTTP; with `certificate_arn` it serves HTTPS on 443 (TLS 1.2/1.3 policy) and redirects HTTP to HTTPS. Access logs to S3 and example listener rules are optional.

## What this creates

- **ALB** `<project>-<env>-alb` (internet-facing by default) in `subnet_ids` with `security_group_ids`, HTTP/2, invalid header fields dropped, defensive desync mitigation.
- **Target group** `<project>-<env>-tg` (`instance` targets on port 80 by default, `ip` for ECS Fargate), HTTP health check on `/` accepting 200-399, 60 s deregistration delay.
- **HTTP listener** on 80: forwards to the target group, or **301-redirects to HTTPS** once `certificate_arn` is set.
- **HTTPS listener** on 443 (only with `certificate_arn`): `ELBSecurityPolicy-TLS13-1-2-Res-2021-06`, extra SNI certificates from `additional_certificate_arns`.
- **Listener rules** from `listener_rules`: path / host conditions that forward to the target group or return a fixed response (the example returns `ok` on `/healthz`).
- Optional **access logs** (`enable_access_logs`): S3 bucket with SSE-S3, public access blocked, TLS-only policy, object ownership enforced and expiry after `access_logs_retention_days`.

## Architecture

```mermaid
flowchart LR
  user((Internet)) -->|80| http[HTTP listener]
  user -->|443| https[HTTPS listener<br/>ACM cert, TLS 1.2+]
  http -->|no cert: forward| tg
  http -.->|cert set: 301| https
  https --> rules[Listener rules] --> tg[Target group<br/>health check /]
  tg --> t1[EC2 / ASG / ECS tasks]
  alb[(ALB)] -. access logs, optional .-> s3[(S3 bucket)]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with Elastic Load Balancing (and S3 for access logs) permissions.
- Apply first: `terraform/aws/foundation/vpc` (VPC + public subnets in 2 AZs) and `terraform/aws/foundation/security-groups` (`alb_security_group_id`).
- For HTTPS: a certificate from `terraform/aws/networking/acm` in the **same region** as the ALB.
- After this folder: register targets by passing `target_group_arn` to `compute/asg` (`target_group_arns`) or `compute/ecs` (`target_type = "ip"`), and point DNS at it with `networking/route53`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `security_group_ids` | Security groups of the ALB (80/443 in, target port out). From foundation/security-groups: terraform output -raw alb_security_group_id | `list(string)` | n/a | yes |
| `subnet_ids` | Subnets in at least two AZs: public subnets for an internet-facing ALB, private ones for an internal ALB. From foundation/vpc: terraform output -json public_subnet_ids | `list(string)` | n/a | yes |
| `vpc_id` | VPC of the target group. From foundation/vpc: terraform output -raw vpc_id | `string` | n/a | yes |
| `access_logs_force_destroy` | Let terraform destroy delete the log bucket even when it still holds logs. Set false in production. | `bool` | `true` | no |
| `access_logs_retention_days` | Days before access log objects expire. | `number` | `30` | no |
| `additional_certificate_arns` | Extra ACM certificates on the HTTPS listener (served by SNI). | `list(string)` | `[]` | no |
| `certificate_arn` | ACM certificate ARN for the HTTPS listener. Set = HTTPS on 443 and HTTP redirects to it; null = HTTP only. From networking/acm: terraform output -raw certificate_arn | `string` | `null` | no |
| `deregistration_delay` | Seconds to drain in-flight requests from a target before removing it (AWS default is 300). | `number` | `60` | no |
| `enable_access_logs` | Write ALB access logs to a new S3 bucket (SSE-S3, public access blocked, TLS-only). | `bool` | `false` | no |
| `enable_deletion_protection` | Block deletion of the ALB. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `health_check` | Target group health check (HTTP on the traffic port). | `object({ path = optional(string, "/") matcher = optional(string, "200-399") interval = optional(number, 30) timeout = optional(number, 5) healthy_threshold = optional(number, 3) unhealthy_threshold = optional(number, 3) })` | `{}` | no |
| `idle_timeout` | Seconds a connection may stay idle. | `number` | `60` | no |
| `internal` | Internal ALB (private IPs only) instead of internet-facing. | `bool` | `false` | no |
| `listener_rules` | Extra rules on the main listener (HTTPS when certificate_arn is set, else HTTP). A rule forwards to the target group unless fixed_response is set. Each rule needs path_patterns and/or host_headers. | `map(object({ priority = number path_patterns = optional(list(string), []) host_headers = optional(list(string), []) fixed_response = optional(object({ status_code = number content_type = optional(string, "text/plain") message_body = optional(string, "") })) }))` | `{}` | no |
| `region` | AWS region to deploy the load balancer into. | `string` | `"us-east-1"` | no |
| `ssl_policy` | TLS security policy of the HTTPS listener. The default allows TLS 1.2 and 1.3 with forward-secret ciphers only. | `string` | `"ELBSecurityPolicy-TLS13-1-2-Res-2021-06"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `target_port` | Port the targets listen on. | `number` | `80` | no |
| `target_protocol` | Protocol from the ALB to the targets. HTTP is usual (TLS ends at the ALB, inside the VPC); HTTPS for end-to-end encryption. | `string` | `"HTTP"` | no |
| `target_type` | instance for EC2 / Auto Scaling groups, ip for ECS Fargate tasks and EKS pods. | `string` | `"instance"` | no |

## Outputs

| Name | Description |
|------|-------------|
| `access_logs_bucket` | S3 bucket receiving access logs (null when disabled). |
| `alb_arn` | ALB ARN (for WAF association in security/waf). |
| `alb_arn_suffix` | ALB ARN suffix, the LoadBalancer dimension of CloudWatch metrics. |
| `alb_dns_name` | DNS name of the ALB. Input alias target for networking/route53. |
| `alb_zone_id` | Hosted zone ID of the ALB, for Route 53 alias records. |
| `http_listener_arn` | HTTP (port 80) listener ARN. |
| `https_listener_arn` | HTTPS (port 443) listener ARN (null without certificate_arn). For CodeDeploy ECS blue/green. |
| `target_group_arn` | Target group ARN. Input target_group_arns for compute/asg, target_group_arn for compute/ecs. |
| `target_group_arn_suffix` | Target group ARN suffix, the TargetGroup dimension of CloudWatch metrics. |
| `target_group_name` | Target group name. |
| `url` | Base URL of the load balancer. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/networking/alb
cp terraform.tfvars.example terraform.tfvars   # set project, owner, vpc_id, subnet_ids, security_group_ids
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the inputs from the other folders:

```bash
cd ../../foundation/vpc && terraform output -raw vpc_id
terraform output -json public_subnet_ids
cd ../security-groups   && terraform output -raw alb_security_group_id
cd ../../networking/acm && terraform output -raw certificate_arn      # optional, enables HTTPS
```

Use the outputs in other folders and test:

```bash
terraform output -raw target_group_arn   # -> compute/asg target_group_arns, compute/ecs target_group_arn
terraform output -raw alb_dns_name       # -> networking/route53 alias records (with alb_zone_id)
curl -i "$(terraform output -raw url)/healthz"
aws elbv2 describe-target-health --target-group-arn "$(terraform output -raw target_group_arn)"
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| ALB hours ($0.0225/h) | on | $16.43 |
| LCUs ($0.008 per LCU-hour) | on | ~$1-6 for light traffic |
| Public IPv4 addresses (one per AZ, internet-facing) | on | $7.30 for 2 AZs |
| Access logs in S3 | off | $0.023 per GB-month stored |
| **Total (defaults, light traffic)** | | **≈ $25-30** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroy the folders that register targets (`compute/asg`, `compute/ecs`) first, or targets are deregistered as part of this destroy.
- If `enable_deletion_protection = true`, set it to `false` and apply first.
- With `access_logs_force_destroy = false`, empty the log bucket before destroying: `aws s3 rm s3://<bucket> --recursive`.

## Security notes

- Only the ALB is public: targets should use the app security group from `foundation/security-groups`, which accepts traffic from the ALB security group only.
- With a certificate, HTTP is redirected to HTTPS and the listener accepts TLS 1.2+ with forward-secret ciphers only.
- `drop_invalid_header_fields` and `desync_mitigation_mode = "defensive"` protect the targets from request smuggling.
- The access log bucket blocks public access, enforces TLS, and only lets the ELB log delivery service write to `alb/AWSLogs/<account>/`.
- For production: HTTPS (`certificate_arn`), `enable_deletion_protection = true`, `enable_access_logs = true`, and an AWS WAF web ACL from `security/waf` (Phase 4).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `At least two subnets in two different Availability Zones must be specified` | Subnets in one AZ | Pass subnets from 2+ AZs |
| `502 Bad Gateway` | Target closed the connection or is not listening on `target_port` | Check the app and port; allow the port from the ALB security group |
| `503 Service Temporarily Unavailable` | No healthy targets registered | Register targets (asg / ecs), check `aws elbv2 describe-target-health` |
| `CertificateNotFound` / `UnsupportedCertificate` | Certificate in another region, or still `PENDING_VALIDATION` | Create the certificate in the ALB region (`networking/acm`) and wait for `ISSUED` |
| `Access Denied for bucket ... Please check S3 bucket permission` | Bucket policy not in place when access logs were enabled | Apply again (the policy is a dependency); in new regions check the log delivery service principal |
| `PriorityInUse` | Two listener rules with the same priority | Give each rule in `listener_rules` a unique priority |
