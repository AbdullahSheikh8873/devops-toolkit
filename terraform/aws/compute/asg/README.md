# AWS — Auto Scaling group (`compute/asg`)

A launch template plus an Auto Scaling group across private subnets, with CPU target tracking, rolling instance refresh on every template change, optional ALB/NLB registration and an optional Spot / mixed-instances mode.

## What this creates

- **Launch template** `<project>-<env>-<name>-lt`: latest Ubuntu 24.04 (or Amazon Linux 2023) AMI from the public SSM parameters, IMDSv2 required, encrypted gp3 root volume, instance profile, user data (`templates/user-data.sh.tftpl`, nginx demo page showing the instance ID and AZ).
- **Auto Scaling group** `<project>-<env>-<name>-asg` in `subnet_ids`: `min 1 / desired 1 / max 3` by default, group metrics enabled (free), `standard` CPU credits on burstable types.
- **Target tracking policy** keeping average CPU at `cpu_target_value` (60%).
- **Instance refresh** (rolling, 90% healthy, skip matching, auto-rollback) whenever the launch template changes, e.g. a new AMI or new user data.
- Optional **target group registration** (`target_group_arns`); the group then switches to **ELB health checks**.
- Optional **mixed instances policy** (`use_mixed_instances_policy`): several instance types and a Spot share with the `price-capacity-optimized` strategy and capacity rebalancing.
- **IAM role + instance profile** with `AmazonSSMManagedInstanceCore`, or reuse one via `iam_instance_profile_name`.
- Provider default tags are copied onto the group (propagated to instances) and the template's volumes and ENIs, since `default_tags` do not reach ASG-launched resources on their own.

## Architecture

```mermaid
flowchart LR
  alb[ALB target group<br/>optional] --> asg
  subgraph asg[Auto Scaling group - private subnets]
    i1[instance AZ a]
    i2[instance AZ b]
  end
  lt[Launch template<br/>IMDSv2, gp3 encrypted] --> asg
  cw[CloudWatch CPU] -->|target 60%| pol[Target tracking policy] --> asg
  ssm[(SSM parameter<br/>latest AMI)] -.-> lt
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with EC2, Auto Scaling, IAM and SSM `GetParameter` permissions.
- Apply first: `terraform/aws/foundation/vpc` (private subnets) and `terraform/aws/foundation/security-groups` (app security group).
- Optional: `terraform/aws/networking/alb` for `target_group_arns` (target type `instance`), `foundation/iam` for a shared instance profile.
- Private subnets need a NAT Gateway (`enable_nat_gateway = true` in the vpc folder) for the nginx demo to install packages.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `security_group_ids` | Security groups attached to every instance. From foundation/security-groups: terraform output -raw app_security_group_id | `list(string)` | n/a | yes |
| `subnet_ids` | Private subnets the group launches instances in (one per AZ). From foundation/vpc: terraform output -json private_subnet_ids | `list(string)` | n/a | yes |
| `additional_policy_arns` | Extra managed policy ARNs attached to the role this folder creates (ignored when iam_instance_profile_name is set). | `list(string)` | `[]` | no |
| `ami_id` | Pin a specific AMI ID (e.g. your golden image) instead of the latest one for os. | `string` | `null` | no |
| `cpu_credits` | CPU credit mode for burstable (t*) instances. standard never bills extra; unlimited can add surplus-credit charges. | `string` | `"standard"` | no |
| `cpu_target_value` | Target average CPU utilization (%) for the target tracking scaling policy. | `number` | `60` | no |
| `desired_capacity` | Initial number of instances. Only used at creation: afterwards the scaling policy owns it. | `number` | `1` | no |
| `enable_detailed_monitoring` | 1-minute CloudWatch metrics instead of 5-minute (~$2.10/month per instance). Makes scaling react faster. | `bool` | `false` | no |
| `enable_nginx_demo` | Install nginx with a page showing the instance ID through user data. Needs outbound internet (NAT Gateway) for the package download. | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `health_check_grace_period` | Seconds after launch before health checks count (time for user data to finish). | `number` | `300` | no |
| `iam_instance_profile_name` | Existing instance profile, e.g. from foundation/iam (terraform output -raw ec2_instance_profile_name). Null = create a dedicated role + profile with SSM access. | `string` | `null` | no |
| `instance_refresh_min_healthy_percentage` | Share of capacity that must stay healthy while an instance refresh replaces instances after a launch template change. | `number` | `90` | no |
| `instance_type` | Primary instance type. The AMI architecture follows it (t4g.* = arm64); every type in mixed_instance_types must have the same architecture. | `string` | `"t3.micro"` | no |
| `kms_key_arn` | Optional customer-managed KMS key ARN for the root volumes. Null = the AWS-managed aws/ebs key. A CMK must allow the AWSServiceRoleForAutoScaling role. | `string` | `null` | no |
| `max_size` | Maximum number of instances. | `number` | `3` | no |
| `metadata_hop_limit` | IMDSv2 PUT response hop limit. 1 blocks containers on the host from instance credentials; use 2 only if containers need IMDS. | `number` | `1` | no |
| `min_size` | Minimum number of instances. | `number` | `1` | no |
| `mixed_instance_types` | Extra instance types for the mixed instances policy (same architecture as instance_type). More types = better Spot availability. | `list(string)` | `["t3a.micro", "t2.micro"]` | no |
| `name` | Role of the instances, used in names: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"app"` | no |
| `on_demand_base_capacity` | Mixed policy: instances that are always On-Demand. | `number` | `0` | no |
| `on_demand_percentage_above_base_capacity` | Mixed policy: On-Demand share above the base. 100 = no Spot, 0 = all Spot (up to ~70-90% cheaper, can be interrupted). | `number` | `100` | no |
| `os` | Operating system of the AMI looked up from the public SSM parameters: ubuntu-24.04 or al2023. Ignored when ami_id is set. | `string` | `"ubuntu-24.04"` | no |
| `region` | AWS region to deploy the Auto Scaling group into. | `string` | `"us-east-1"` | no |
| `root_volume_size` | Root volume size in GiB (gp3, encrypted). | `number` | `10` | no |
| `spot_allocation_strategy` | Mixed policy: how Spot capacity is chosen. | `string` | `"price-capacity-optimized"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `target_group_arns` | ALB/NLB target groups to register instances in; the group then uses ELB health checks. From networking/alb: terraform output -raw target_group_arn | `list(string)` | `[]` | no |
| `use_mixed_instances_policy` | Use a mixed instances policy (several instance types, optional Spot) instead of a single launch template. | `bool` | `false` | no |
| `user_data` | Your own user data script (plain text). Overrides enable_nginx_demo when set. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `ami_id` | AMI in the launch template. |
| `autoscaling_group_arn` | Auto Scaling group ARN. |
| `autoscaling_group_name` | Auto Scaling group name (for CodeDeploy deployment groups and CloudWatch alarms). |
| `iam_role_name` | Instance role created by this folder (null when iam_instance_profile_name is passed in). |
| `instance_profile_name` | Instance profile used by the instances. |
| `launch_template_id` | Launch template ID. |
| `launch_template_latest_version` | Latest launch template version (the one the group uses). |
| `scaling_policy_arn` | ARN of the CPU target tracking scaling policy. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/compute/asg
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
cd ../../networking/alb   && terraform output -raw target_group_arn     # optional
```

Watch the group and an instance refresh:

```bash
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$(terraform output -raw autoscaling_group_name)" \
  --query 'AutoScalingGroups[0].Instances[].[InstanceId,AvailabilityZone,LifecycleState,HealthStatus]' --output table
aws autoscaling describe-instance-refreshes --auto-scaling-group-name "$(terraform output -raw autoscaling_group_name)"
```

Use Spot for most capacity (interruptible, much cheaper):

```hcl
use_mixed_instances_policy               = true
on_demand_base_capacity                  = 1   # always keep one On-Demand instance
on_demand_percentage_above_base_capacity = 0   # everything above it on Spot
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| 1 x `t3.micro` On-Demand | on | $7.59 per instance |
| gp3 root volume, 10 GiB | on | $0.80 per instance |
| Auto Scaling, launch template, group metrics | on | $0 |
| Scale-out to `max_size = 3` | on demand | up to ~$25 |
| Spot instead of On-Demand (`on_demand_percentage_above_base_capacity = 0`) | off | typically 60-70% less for t3 |
| Detailed monitoring | off | ~$2.10 per instance |
| **Total (defaults, 1 instance)** | | **≈ $8.40** |

The NAT Gateway the instances need for internet access is billed in `foundation/vpc` (~$33/month). Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Terraform terminates the instances by setting the group to 0 first; this takes a few minutes.
- Destroy this folder before the ALB whose target group it uses, and before the vpc / security-groups folders.

## Security notes

- IMDSv2 is required; `metadata_hop_limit = 1` keeps containers on the host away from instance credentials.
- Root volumes are always encrypted. A customer-managed `kms_key_arn` must grant the `AWSServiceRoleForAutoScaling` service-linked role use of the key, or launches fail.
- No SSH key pair: connect with `aws ssm start-session --target <instance-id>`.
- Keep the instances in private subnets and let only the ALB security group reach them (`app_security_group_id` from `foundation/security-groups`).
- For production: `min_size >= 2` across at least two AZs, a target group with HTTPS on the ALB, and a golden AMI pinned with `ami_id`.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Instances keep being replaced (`ELB health check failed`) | App not ready within `health_check_grace_period`, or the target group health check path fails | Raise `health_check_grace_period`; check the target group health check path and the security group from the ALB |
| `Client.InvalidKMSKey.InvalidState` / instances terminate at launch | The customer-managed key does not allow the Auto Scaling service-linked role | Add `AWSServiceRoleForAutoScaling` to the key policy (kms:CreateGrant, Decrypt, GenerateDataKey*) |
| nginx not installed, instances unhealthy behind the ALB | Private subnets have no NAT Gateway | `enable_nat_gateway = true` in `foundation/vpc`, or bake nginx into an AMI and set `ami_id` |
| `InvalidParameterCombination ... architecture` in a mixed policy | An override type has another architecture than `instance_type` | Keep `mixed_instance_types` in the same family architecture (all x86_64 or all Graviton) |
| `An active instance refresh already exists` | A previous refresh is still running | Wait, or cancel with `aws autoscaling cancel-instance-refresh` |
| `ValidationError: Max bound ... must be greater than or equal to min` | Size variables out of order | Keep `min_size <= desired_capacity <= max_size` |
