# AWS — ECS on Fargate (`compute/ecs`)

An ECS cluster with Fargate and Fargate Spot capacity providers, a sample nginx task, and a service in private subnets with deployment circuit breaker, optional ALB registration and CPU-based service auto scaling.

## What this creates

- **ECS cluster** `<project>-<env>-cluster` with the `FARGATE` and `FARGATE_SPOT` capacity providers; Container Insights behind `enable_container_insights` (off).
- **Task definition** `<project>-<env>-<name>`: one container (`public.ecr.aws/nginx/nginx:stable-alpine` by default, or your ECR image), 0.25 vCPU / 512 MiB, awsvpc networking, logs to CloudWatch, plain `container_environment` plus `container_secrets` from Secrets Manager / SSM.
- **Service** with `capacity_provider_strategy` (all On-Demand by default), platform `LATEST`, ECS managed tags, optional **ALB attachment** (`target_group_arn`) and optional **ECS Exec**. Deployments by `deployment_controller`:
  - `ECS` (default): rolling updates with the deployment circuit breaker and rollback;
  - `CODE_DEPLOY`: blue/green through `terraform/aws/cicd/codedeploy`. The service starts on the blue target group (`target_group_arn`); afterwards CodeDeploy owns the task definition and the active target group, and Terraform ignores changes to them.
- **Service auto scaling**: target tracking on average CPU (60%), 1-3 tasks.
- **IAM**: an execution role (image pull, logs, only the listed secrets) and a separate task role for the application (`task_role_policy_arns`), both limited to this account.
- **CloudWatch log group** `/ecs/<project>-<env>-<name>` with 14-day retention.

## Architecture

```mermaid
flowchart LR
  alb[ALB target group<br/>target_type ip, optional] --> svc
  subgraph cluster[ECS cluster]
    svc[Service<br/>rolling or CODE_DEPLOY] --> t1[Fargate task]
    svc --> t2[Fargate task]
  end
  t1 & t2 -->|awslogs| cw[CloudWatch Logs]
  t1 -. pull .-> img[(ECR / ECR Public)]
  as[App Auto Scaling<br/>CPU 60%] --> svc
  sec[(Secrets Manager / SSM)] -. secrets .-> t1
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with ECS, IAM, CloudWatch Logs and Application Auto Scaling permissions.
- Apply first: `terraform/aws/foundation/vpc` and `terraform/aws/foundation/security-groups`.
- Tasks must reach the image registry: private subnets with a NAT Gateway (or, for ECR images only, the `ecr.api`, `ecr.dkr` and `logs` interface endpoints plus the S3 gateway endpoint), or public subnets with `assign_public_ip = true`.
- Optional: `terraform/aws/networking/alb` with `target_type = "ip"` for `target_group_arn`. The app security group must allow `container_port` from the ALB security group (`app_ports` in `foundation/security-groups`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `security_group_ids` | Security groups for the task ENIs. From foundation/security-groups: terraform output -raw app_security_group_id | `list(string)` | n/a | yes |
| `subnet_ids` | Subnets for the tasks: private subnets (need a NAT Gateway or VPC endpoints to pull images), or public subnets with assign_public_ip = true. From foundation/vpc: terraform output -json private_subnet_ids | `list(string)` | n/a | yes |
| `assign_public_ip` | Give tasks a public IP. Only for public subnets without a NAT Gateway (lab setups): the security group still controls inbound access. | `bool` | `false` | no |
| `autoscaling_cpu_target` | Target average CPU utilization (%) of the service. | `number` | `60` | no |
| `autoscaling_max_capacity` | Maximum number of tasks. | `number` | `3` | no |
| `autoscaling_min_capacity` | Minimum number of tasks. | `number` | `1` | no |
| `capacity_provider_strategy` | How tasks are spread over FARGATE and FARGATE_SPOT (up to ~70% cheaper, can be interrupted). Default: all On-Demand Fargate. | `list(object({ capacity_provider = string weight = number base = optional(number, 0) }))` | `[ { capacity_provider = "FARGATE", weight = 1, base = 1 }, ]` | no |
| `container_environment` | Plain environment variables for the container. Use container_secrets for anything sensitive. | `map(string)` | `{}` | no |
| `container_image` | Container image. Default: nginx from ECR Public (no Docker Hub rate limits). For your ECR repo: &lt;account&gt;.dkr.ecr.&lt;region&gt;.amazonaws.com/&lt;repo&gt;:&lt;tag&gt;. | `string` | `"public.ecr.aws/nginx/nginx:stable-alpine"` | no |
| `container_port` | Port the container listens on (also the target group port). | `number` | `80` | no |
| `container_secrets` | Secrets injected as environment variables: name =&gt; Secrets Manager secret ARN or SSM parameter ARN. The execution role gets read access to exactly these. | `map(string)` | `{}` | no |
| `cpu_architecture` | Task CPU architecture. ARM64 (Graviton) is ~20% cheaper; the image must support it (the default nginx image does). | `string` | `"X86_64"` | no |
| `deployment_controller` | ECS = rolling updates by ECS (Terraform or CodePipeline's ECS action roll out new task definitions). CODE_DEPLOY = blue/green through cicd/codedeploy: needs target_group_arn (the blue group), and CodeDeploy then owns the task definition and active target group. Changing it replaces the service. | `string` | `"ECS"` | no |
| `desired_count` | Initial number of tasks. Only used at creation when auto scaling is on: afterwards the scaling policy owns it. | `number` | `1` | no |
| `enable_autoscaling` | Target tracking auto scaling of the task count on average CPU. | `bool` | `true` | no |
| `enable_container_insights` | CloudWatch Container Insights for the cluster (custom metrics billed per task, roughly $1-3/month per task). | `bool` | `false` | no |
| `enable_execute_command` | Allow `aws ecs execute-command` (shell into running containers through SSM). Needs outbound access to SSM. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `health_check_grace_period_seconds` | Seconds the service ignores failing load balancer health checks after a task starts (only with target_group_arn). | `number` | `60` | no |
| `log_kms_key_arn` | Optional KMS key ARN for the log group. The key policy must allow the logs.&lt;region&gt;.amazonaws.com service. | `string` | `null` | no |
| `log_retention_days` | CloudWatch Logs retention for container logs, in days. | `number` | `14` | no |
| `name` | Service name, used in resource names: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"web"` | no |
| `readonly_root_filesystem` | Mount the container root filesystem read-only. The default nginx image writes to /var/cache and /var/run, so it is off; turn it on for images built for it. | `bool` | `false` | no |
| `region` | AWS region to deploy the ECS cluster into. | `string` | `"us-east-1"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `target_group_arn` | ALB target group (target_type = ip) to register tasks in. Null = no load balancer. From networking/alb: terraform output -raw target_group_arn | `string` | `null` | no |
| `task_cpu` | Task CPU units (256 = 0.25 vCPU). Must be a valid Fargate CPU/memory pair. | `number` | `256` | no |
| `task_memory` | Task memory in MiB. 256 CPU allows 512, 1024 or 2048. | `number` | `512` | no |
| `task_role_policy_arns` | Managed policy ARNs for the task role (what the application may call). | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
|------|-------------|
| `cluster_arn` | ECS cluster ARN. |
| `cluster_name` | ECS cluster name. |
| `container_name` | Container name in the task definition (needed for load balancer and pipeline image definitions). |
| `deployment_controller` | Deployment controller of the service: ECS (rolling) or CODE_DEPLOY (blue/green via cicd/codedeploy). |
| `execution_role_arn` | Task execution role ARN. |
| `log_group_name` | CloudWatch log group of the containers. |
| `service_name` | ECS service name (for CodeDeploy / CodePipeline ECS deploy actions). |
| `task_definition_arn` | Task definition ARN including its revision. |
| `task_definition_family` | Task definition family. |
| `task_role_arn` | Task role ARN (application permissions). |
| `task_role_name` | Task role name: attach more application policies to it. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/compute/ecs
cp terraform.tfvars.example terraform.tfvars   # set project, owner, subnet_ids, security_group_ids
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the inputs from the other folders:

```bash
cd ../../foundation/vpc   && terraform output -json private_subnet_ids
cd ../security-groups     && terraform output -raw app_security_group_id
cd ../../networking/alb   && terraform output -raw target_group_arn   # optional, target_type = "ip"
```

Check the service and follow the logs:

```bash
aws ecs describe-services --cluster "$(terraform output -raw cluster_name)" --services "$(terraform output -raw service_name)" \
  --query 'services[0].{running:runningCount,desired:desiredCount,events:events[0:3][].message}'
aws logs tail "$(terraform output -raw log_group_name)" --follow
```

Deploy a new image version: change `container_image` and apply (a new task definition revision rolls out; the circuit breaker rolls back if it never gets healthy). With `enable_execute_command = true`:

```bash
aws ecs execute-command --cluster <cluster> --task <task-id> --container web --interactive --command "/bin/sh"
```

**Blue/green with CodeDeploy:** set `deployment_controller = "CODE_DEPLOY"` and `target_group_arn` to the blue target group, apply, then create a second (green) target group (`target_type = "ip"`) on the same ALB and pass both groups, the listener ARN and `cluster_name` / `service_name` from this folder to `ecs_deployment` in `terraform/aws/cicd/codedeploy`. From then on, deploy new images through CodeDeploy (or `cicd/codepipeline` with `deploy_target = "codedeploy-ecs"`), not by changing `container_image` here: Terraform no longer updates the service's task definition. Switching the controller on an existing service **replaces the service** (a short outage), so pick it before the service takes traffic.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| 1 Fargate task, 0.25 vCPU / 0.5 GB, X86_64, On-Demand | on | $9.01 per task |
| Same task on ARM64 | off | $7.21 per task |
| Same task on Fargate Spot | off | ~$2.70-3.60 per task (interruptible) |
| Scale-out to `autoscaling_max_capacity = 3` | on demand | up to ~$27 |
| CloudWatch Logs | on | $0.50 per GB ingested |
| Container Insights | off | ~$1-3 per task (custom metrics) |
| Cluster, service, auto scaling | on | $0 |
| **Total (defaults, 1 task)** | | **≈ $9** |

The NAT Gateway private tasks need to pull images is billed in `foundation/vpc` (~$33/month). Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- The service is drained and deleted before the cluster; this takes a minute or two.
- Destroy this folder before the ALB whose target group it uses and before the vpc / security-groups folders.
- Old task definition revisions stay as `INACTIVE` (free); delete them in the console if you want a clean account.

## Security notes

- Separate execution and task roles: the application never gets the image-pull/secret-read permissions, and the execution role can read only the secrets listed in `container_secrets`. Secrets encrypted with a customer-managed KMS key also need `kms:Decrypt` on that key (add a policy to the execution role).
- Tasks run in private subnets without public IPs by default; only the ALB security group should reach them.
- Never put secrets in `container_environment`: they show in the task definition. Use `container_secrets`.
- `readonly_root_filesystem = true` is recommended for your own images (the sample nginx image needs a writable filesystem, which is why it is off).
- For production: images from your own ECR repository pinned by tag or digest, `enable_container_insights = true`, at least 2 tasks over 2 AZs, `log_kms_key_arn`.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `CannotPullContainerError ... i/o timeout` | No route to the registry from the subnets | NAT Gateway in `foundation/vpc`, or public subnets + `assign_public_ip = true`; ECR images can also use VPC endpoints |
| `ResourceInitializationError: unable to pull secrets or registry auth` | Execution role cannot read a secret, or no network path to Secrets Manager/SSM | Check the ARNs in `container_secrets`, add `kms:Decrypt` for CMK-encrypted secrets, fix outbound access |
| Tasks start and stop, `Task failed ELB health checks` | Health check path/port wrong or the app SG does not allow the ALB | Fix the target group health check; allow `container_port` from the ALB SG |
| `The target group ... has a target type of instance, which is incompatible with awsvpc` | ALB target group uses `instance` targets | Create the target group with `target_type = "ip"` in `networking/alb` |
| `Invalid CPU or memory value specified` | Not a valid Fargate CPU/memory pair | 256 CPU: 512-2048 MiB; 512: 1024-4096; 1024: 2048-8192 ... |
| `deployment_controller = CODE_DEPLOY needs target_group_arn` | Blue/green without a load balancer | Set `target_group_arn` to the blue target group |
| `Unable to update task definition on services with a CODE_DEPLOY deployment controller` | Service updated outside CodeDeploy | Deploy through `cicd/codedeploy`; this folder already ignores task definition changes in that mode |
| `exec format error` in the container log | Image architecture differs from `cpu_architecture` | Build a multi-arch image or set the matching `cpu_architecture` |
