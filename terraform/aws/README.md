# AWS Terraform templates

37 self-contained Terraform folders for AWS (`00-backend` plus 36 service folders). Each one runs on its own: `cd` into it, copy `terraform.tfvars.example` to `terraform.tfvars`, `terraform init`, `terraform plan`, `terraform apply`. Inputs from other folders (VPC ID, subnet IDs, security group IDs, topic ARNs ...) are plain variables; each folder's README shows which `terraform output` gives them. Standards for every folder are in [CONVENTIONS.md](../../CONVENTIONS.md).

All folders use Terraform >= 1.10, the AWS provider `~> 6.0`, default tags (`Project`, `Environment`, `Owner`, `ManagedBy`), cheapest working defaults and a committed `.terraform.lock.hcl` for linux_amd64, darwin_arm64 and windows_amd64.

## Index

"Depends on" lists the folders whose outputs are **required** inputs; folders in *(italics)* are optional integrations. Every folder can also keep its state in the `00-backend` bucket (`backend.tf.example`). Costs are rough monthly figures for the defaults in us-east-1 with light use; see each README for the breakdown.

| Category | Service | Path | What it creates | Rough cost / month | Depends on |
|---|---|---|---|---|---|
| Bootstrap | Terraform state | [`00-backend`](00-backend/) | Versioned, encrypted S3 state bucket with native locking (`use_lockfile`); optional DynamoDB lock table | ≈ $1 | — |
| Foundation | Billing & budgets | [`foundation/billing-budgets`](foundation/billing-budgets/) | Monthly cost budget with email alerts, optional per-service budget, Cost Anomaly Detection | $0 | — |
| Foundation | IAM | [`foundation/iam`](foundation/iam/) | Password policy, groups with MFA enforcement, optional users, EC2 instance role (SSM), GitHub Actions OIDC role, example policy | $0 | — |
| Foundation | VPC | [`foundation/vpc`](foundation/vpc/) | Public / private / database subnets across AZs, IGW, optional NAT Gateway, S3 gateway endpoint, flow logs, optional interface endpoints | ≈ $0–1 (NAT ≈ $33 each) | — |
| Foundation | Security groups | [`foundation/security-groups`](foundation/security-groups/) | Tiered SGs: ALB → app → database / Redis / EFS, plus bastion | $0 | `foundation/vpc` |
| Compute | EC2 | [`compute/ec2`](compute/ec2/) | One hardened instance (IMDSv2, encrypted gp3, SSM access, nginx demo), optional EIP | ≈ $8.40 | `foundation/vpc`, `foundation/security-groups` |
| Compute | Auto Scaling | [`compute/asg`](compute/asg/) | Launch template + ASG with CPU target tracking, instance refresh, optional Spot mix | ≈ $8.40 per instance | `foundation/vpc`, `foundation/security-groups`, *(`networking/alb`)* |
| Compute | Lambda | [`compute/lambda`](compute/lambda/) | Python 3.12 function from `src/`, least-privilege role, log group, optional VPC / DLQ / Function URL | ≈ $0 | *(`foundation/vpc`)* |
| Compute | ECS (Fargate) | [`compute/ecs`](compute/ecs/) | Cluster with Fargate / Fargate Spot, sample task, service in private subnets (rolling or CodeDeploy blue/green), auto scaling | ≈ $9 per task | `foundation/vpc`, `foundation/security-groups`, *(`networking/alb`, `storage/ecr`)* |
| Compute | EKS | [`compute/eks`](compute/eks/) | EKS cluster, managed node group, access entries, core add-ons, Pod Identity, KMS secrets encryption | **≈ $106** | `foundation/vpc` (with NAT) |
| Networking | ALB | [`networking/alb`](networking/alb/) | Application Load Balancer, target group, HTTP or HTTPS (redirect) listeners, optional access logs | ≈ $25–30 | `foundation/vpc`, `foundation/security-groups`, *(`networking/acm`)* |
| Networking | NLB | [`networking/nlb`](networking/nlb/) | Network Load Balancer, TCP listener and target group, cross-zone toggle | ≈ $25–30 | `foundation/vpc`, *(`networking/acm`)* |
| Networking | Route 53 | [`networking/route53`](networking/route53/) | Public hosted zone (or existing), alias and standard records, optional health checks | ≈ $0.50 | *(`networking/alb`, `networking/cloudfront`)* |
| Networking | ACM | [`networking/acm`](networking/acm/) | Public certificate with DNS validation in Route 53 | $0 | `networking/route53` |
| Networking | CloudFront | [`networking/cloudfront`](networking/cloudfront/) | Distribution in front of a private S3 bucket (OAC), security headers, optional domain and WAF | ≈ $0–1 | *(`networking/acm` in us-east-1, `networking/route53`, `security/waf`)* |
| Networking | API Gateway | [`networking/api-gateway`](networking/api-gateway/) | HTTP API with Lambda proxy, access logs, throttling, optional CORS / JWT / custom domain | ≈ $0–1 | `compute/lambda`, *(`networking/acm`, `networking/route53`)* |
| Storage | S3 | [`storage/s3`](storage/s3/) | Private, encrypted, versioned bucket with TLS-only policy and lifecycle tiering; optional website | ≈ $0.25 (10 GB) | *(`security/kms`)* |
| Storage | EBS | [`storage/ebs`](storage/ebs/) | Encrypted gp3 volume, optional attachment, DLM snapshot schedule | ≈ $1–1.50 | *(`compute/ec2`, `security/kms`)* |
| Storage | EFS | [`storage/efs`](storage/efs/) | Encrypted file system, mount targets, access point, IA lifecycle, backup toggle | ≈ $1.50 (5 GB) | `foundation/vpc`, `foundation/security-groups` |
| Storage | ECR | [`storage/ecr`](storage/ecr/) | Private repositories with scan on push, immutable tags, lifecycle policy, optional cross-account pull | ≈ $0.20 | *(`security/kms`)* |
| Database | RDS | [`database/rds`](database/rds/) | Private PostgreSQL / MySQL on `db.t4g.micro`, encrypted, managed master password, backups | ≈ $14.50 | `foundation/vpc`, `foundation/security-groups` |
| Database | DynamoDB | [`database/dynamodb`](database/dynamodb/) | On-demand table, GSI example, PITR, SSE, TTL, optional streams | ≈ $0–1 | — |
| Database | ElastiCache | [`database/elasticache`](database/elasticache/) | Valkey / Redis replication group on `cache.t4g.micro`, TLS, AUTH token in Secrets Manager | ≈ $10 | `foundation/vpc`, `foundation/security-groups` |
| Messaging | SQS | [`messaging/sqs`](messaging/sqs/) | Encrypted queue + DLQ with redrive, long polling, TLS-only policy, optional FIFO | ≈ $0 | — |
| Messaging | SNS | [`messaging/sns`](messaging/sns/) | Encrypted topic, topic policy, email / SQS / Lambda subscriptions | ≈ $0 | *(`messaging/sqs`, `compute/lambda`, `security/kms`)* |
| Messaging | EventBridge | [`messaging/eventbridge`](messaging/eventbridge/) | Custom bus, pattern rule with targets and DLQ, Scheduler example, optional archive | ≈ $0–1 | *(`compute/lambda`, `messaging/sqs`, `messaging/sns` as targets)* |
| Security | KMS | [`security/kms`](security/kms/) | Customer-managed key with yearly rotation, aliases, key policy for admins, users and AWS services | ≈ $1–3 | — |
| Security | Secrets Manager | [`security/secrets-manager`](security/secrets-manager/) | Secret with a generated password, optional rotation, resource policy, read policy | ≈ $0.40 | *(`security/kms`, rotation Lambda)* |
| Security | SSM Parameter Store | [`security/ssm-parameter-store`](security/ssm-parameter-store/) | String / StringList / SecureString parameters under `/<project>/<env>/`, read policy | $0 | *(`security/kms`)* |
| Security | WAF | [`security/waf`](security/waf/) | WAFv2 web ACL (REGIONAL or CLOUDFRONT), AWS managed rule groups, rate limit, IP block list, logging | ≈ $10–11 | *(`networking/alb`, REST API stage; `networking/cloudfront` uses its ARN)* |
| Security | CloudTrail | [`security/cloudtrail`](security/cloudtrail/) | Multi-region trail, encrypted S3 bucket, log file validation, CloudWatch Logs, optional S3 data events | ≈ $1–3 | *(`security/kms`)* |
| Monitoring | CloudWatch | [`monitoring/cloudwatch`](monitoring/cloudwatch/) | Log groups, metric filter, EC2 / ALB / RDS alarms, composite alarm, dashboard | ≈ $0.50–1 | *(`messaging/sns` for actions; `compute/ec2`, `networking/alb`, `database/rds` to watch)* |
| Monitoring | User Notifications | [`monitoring/user-notifications`](monitoring/user-notifications/) | Notification hubs, email contacts, configuration and event rule for CloudWatch alarm state changes | $0 | *(`monitoring/cloudwatch` alarms)* |
| CI/CD | CodeBuild | [`cicd/codebuild`](cicd/codebuild/) | Docker build project (privileged), role, logs, sample `buildspec.yml` that pushes to ECR, optional S3 cache | ≈ $0–2 | `storage/ecr` |
| CI/CD | CodeDeploy | [`cicd/codedeploy`](cicd/codedeploy/) | Application with EC2/ASG in-place and ECS blue/green groups, role, auto rollback, sample appspec files | $0 | `compute/asg` or `compute/ec2`, and/or `compute/ecs` + `networking/alb` (blue/green) |
| CI/CD | CodePipeline | [`cicd/codepipeline`](cicd/codepipeline/) | V2 pipeline GitHub → CodeBuild → optional approval → ECS or CodeDeploy, artifact bucket, GitHub connection | ≈ $0–1 | `cicd/codebuild`, plus `compute/ecs` or `cicd/codedeploy` |
| AI | Bedrock | [`ai/bedrock`](ai/bedrock/) | Invoke policy/role for listed models, guardrail + version, invocation logging to S3 and CloudWatch, `scripts/invoke.py` | ≈ $0–2 + tokens | — |

The expensive ones: **EKS (≈ $106)**, **NAT Gateways (≈ $33 each)**, **load balancers (≈ $25–30 each)**, RDS, ElastiCache and WAF. Run them only while practising and destroy them afterwards.

## Recommended apply order

```mermaid
flowchart LR
  backend[00-backend] --> budgets[billing-budgets] --> iam --> vpc --> sg[security-groups]
  sg --> sec[kms · cloudtrail · sns]
  sec --> edge[route53 → acm]
  edge --> data[storage · database · secrets]
  data --> lb[alb / nlb · waf]
  lb --> compute[ec2 · asg · lambda · ecs · eks]
  compute --> front[api-gateway · cloudfront · sqs · eventbridge]
  front --> mon[cloudwatch · user-notifications]
  mon --> cicd[codebuild → codedeploy → codepipeline]
```

1. **`00-backend`** — state bucket (local state; copy its `backend.tf` snippet into the other folders).
2. **`foundation/billing-budgets`** — budget alerts before anything that costs money (in a brand-new account, run it even before the backend).
3. **`foundation/iam`** — groups, MFA, instance role, GitHub OIDC role.
4. **`foundation/vpc`** → **`foundation/security-groups`**.
5. **`security/kms`** (keys for S3, SNS, ECR, EBS, logs) → **`security/cloudtrail`** (audit trail from day one) → **`messaging/sns`** (alert topic).
6. **`networking/route53`** (hosted zone) → **`networking/acm`** (certificates; a CloudFront certificate must be in us-east-1).
7. **Data:** `storage/s3`, `storage/ecr`, `storage/efs`, `database/dynamodb`, `database/rds`, `database/elasticache`, `security/secrets-manager`, `security/ssm-parameter-store`, `messaging/sqs`.
8. **`networking/alb`** / **`networking/nlb`** → **`security/waf`** (REGIONAL ACL associated with the ALB, or CLOUDFRONT ACL for step 10).
9. **Compute:** `compute/ec2` (then `storage/ebs` to attach a volume), `compute/asg`, `compute/lambda`, `compute/ecs`, `compute/eks`.
10. **Front doors and events:** `networking/api-gateway` (needs the Lambda), `networking/cloudfront` (S3 origin, ACM, WAF), `messaging/eventbridge`; then go back to `networking/route53` to add alias records for the ALB / CloudFront.
11. **Monitoring:** `monitoring/cloudwatch` (alarms on the resources above, actions to the SNS topic) → `monitoring/user-notifications`.
12. **CI/CD:** `cicd/codebuild` → `cicd/codedeploy` (if deploying with CodeDeploy) → `cicd/codepipeline` (approve the GitHub connection once in the console).
13. **`ai/bedrock`** — independent; apply whenever needed (enable model access in the console first).

**Destroy in reverse order** (CI/CD and monitoring first, `foundation/vpc`, `foundation/iam` and `00-backend` last). For folders that hold data or keys (`00-backend`, `storage/s3`, `database/*`, `security/secrets-manager`, `security/kms`), read the Destroy section of their README before running `terraform destroy`: some need protection settings switched off or keep data for a recovery window.

## Checks

Every folder passes `terraform fmt -check`, `terraform init -backend=false`, `terraform validate`, `tflint` (repo `.tflint.hcl`) and `checkov`; accepted checkov findings carry an inline `#checkov:skip=<id>:<reason>`. The Inputs/Outputs tables in each README are generated with `python3 scripts/tfdocs.py <folder>`. Nothing in this repo runs `terraform plan` or `apply` against a real account; applying is your call.
