# AWS — EC2 instance (`compute/ec2`)

A single EC2 instance with secure defaults: latest Ubuntu 24.04 (or Amazon Linux 2023) AMI, IMDSv2 only, encrypted gp3 root volume, SSM Session Manager access instead of SSH, and a demo nginx page from user data.

## What this creates

- **EC2 instance** `<project>-<env>-<name>` (`t3.micro` default) in `subnet_id` with `security_group_ids`.
- **AMI** from the public SSM parameters: Canonical Ubuntu 24.04 (`os = "ubuntu-24.04"`, default) or Amazon Linux 2023 (`os = "al2023"`). The architecture follows the instance type automatically (`t4g.*` gets an arm64 AMI). Pin one with `ami_id`.
- **Root volume**: gp3, encrypted (aws/ebs key or `kms_key_arn`), deleted with the instance.
- **IMDSv2 required** (`http_tokens = "required"`, hop limit 1).
- **IAM role + instance profile** with `AmazonSSMManagedInstanceCore` (plus `additional_policy_arns`), or reuse an existing profile via `iam_instance_profile_name` (e.g. the one from `foundation/iam`).
- **User data** (`templates/user-data.sh.tftpl`) installing nginx with a page that shows the instance ID and AZ (`enable_nginx_demo`), or your own `user_data`.
- Optional **key pair** from `public_key_path` and optional **Elastic IP** (`enable_elastic_ip`).
- Burstable instances use `cpu_credits = "standard"`, so they never bill surplus CPU credits.

## Architecture

```mermaid
flowchart LR
  you((You)) -->|aws ssm start-session| ssm[SSM Session Manager]
  ssm --> ec2[EC2 instance<br/>IMDSv2, gp3 encrypted]
  ssmp[(SSM public parameter<br/>latest AMI)] -.-> ec2
  ec2 --- role[IAM role<br/>AmazonSSMManagedInstanceCore]
  user((Browser)) -.->|80, only if public IP + SG allows| ec2
  eip[Elastic IP<br/>optional] -.-> ec2
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2 and the [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html) for `aws ssm start-session`.
- Credentials with EC2, IAM (role and instance profile) and SSM `GetParameter` permissions.
- Apply first: `terraform/aws/foundation/vpc` (subnet) and `terraform/aws/foundation/security-groups` (security group). Optional: `foundation/iam` for a shared instance profile.
- The instance needs outbound internet for the nginx install and for SSM: a public subnet with `associate_public_ip_address = true`, or a private subnet with a NAT Gateway (or the SSM interface endpoints from the vpc folder, but then apt/dnf still has no internet).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `security_group_ids` | Security groups attached to the instance. From foundation/security-groups: terraform output -raw app_security_group_id | `list(string)` | n/a | yes |
| `subnet_id` | Subnet to launch the instance in. Public subnet for a directly reachable demo, private subnet behind an ALB. From foundation/vpc: terraform output -json public_subnet_ids / private_subnet_ids | `string` | n/a | yes |
| `additional_policy_arns` | Extra managed policy ARNs attached to the role this folder creates (ignored when iam_instance_profile_name is set). | `list(string)` | `[]` | no |
| `ami_id` | Pin a specific AMI ID instead of the latest one for os. Set os to the matching family so the demo user data uses the right package manager. | `string` | `null` | no |
| `associate_public_ip_address` | Give the instance a public IPv4 address (only works in a public subnet; AWS charges ~$3.65/month per public IPv4). | `bool` | `false` | no |
| `cpu_credits` | CPU credit mode for burstable (t*) instances. standard never bills extra; unlimited can add surplus-credit charges. | `string` | `"standard"` | no |
| `disable_api_termination` | Termination protection. Off for easy cleanup; turn on for production instances. | `bool` | `false` | no |
| `enable_detailed_monitoring` | 1-minute CloudWatch metrics instead of 5-minute (~$2.10/month per instance). | `bool` | `false` | no |
| `enable_elastic_ip` | Attach an Elastic IP (a stable public IPv4 that survives stop/start). Only for instances in a public subnet. | `bool` | `false` | no |
| `enable_nginx_demo` | Install nginx with a demo page through user data. Needs outbound internet (public IP or NAT Gateway) for the package download. | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `iam_instance_profile_name` | Existing instance profile to attach, e.g. from foundation/iam (terraform output -raw ec2_instance_profile_name). Null = create a dedicated role + profile with SSM access. | `string` | `null` | no |
| `instance_type` | EC2 instance type. The AMI architecture (x86_64 or arm64) follows it automatically, e.g. t4g.micro gets an arm64 AMI. | `string` | `"t3.micro"` | no |
| `kms_key_arn` | Optional customer-managed KMS key ARN for the root volume. Null = the AWS-managed aws/ebs key. | `string` | `null` | no |
| `name` | Role of the instance, used in its name: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"web"` | no |
| `os` | Operating system of the AMI looked up from the public SSM parameters: ubuntu-24.04 or al2023 (Amazon Linux 2023). Ignored when ami_id is set. | `string` | `"ubuntu-24.04"` | no |
| `public_key_path` | Path to an SSH public key (e.g. ~/.ssh/id_ed25519.pub) to create a key pair from. Null = no key pair: use SSM Session Manager instead (recommended). | `string` | `null` | no |
| `region` | AWS region to launch the instance in. | `string` | `"us-east-1"` | no |
| `root_volume_size` | Root volume size in GiB (gp3, encrypted). | `number` | `10` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `user_data` | Your own user data script. Overrides enable_nginx_demo when set. Changing it replaces the instance. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `ami_id` | AMI the instance was launched from. |
| `availability_zone` | Availability Zone of the instance. |
| `iam_role_name` | Instance role created by this folder (null when iam_instance_profile_name is passed in). |
| `instance_arn` | EC2 instance ARN. |
| `instance_id` | EC2 instance ID. Input instance_id for storage/ebs; target for an ALB/NLB target group. |
| `instance_profile_name` | Instance profile attached to the instance. |
| `key_name` | Key pair name (null when public_key_path is not set). |
| `private_ip` | Private IPv4 address. |
| `public_ip` | Public IPv4 address: the Elastic IP when enabled, otherwise the auto-assigned one (null in a private subnet). |
| `ssm_start_session_command` | Open a shell on the instance through SSM Session Manager (needs the Session Manager plugin for the AWS CLI). |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/compute/ec2
cp terraform.tfvars.example terraform.tfvars   # set project, owner, subnet_id, security_group_ids
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the inputs from the other folders:

```bash
cd ../../foundation/vpc && terraform output -json public_subnet_ids      # or private_subnet_ids
cd ../security-groups   && terraform output -raw app_security_group_id
cd ../iam               && terraform output -raw ec2_instance_profile_name  # optional
```

Connect without SSH and check nginx:

```bash
$(terraform output -raw ssm_start_session_command)
curl -s localhost        # inside the session
```

To roll the instance onto the newest AMI (the AMI is ignored after creation so a new release does not replace it on every apply):

```bash
terraform apply -replace=aws_instance.this
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| `t3.micro` on-demand (730 h) | on | $7.59 (free tier eligible for 12 months on new accounts) |
| gp3 root volume, 10 GiB | on | $0.80 |
| Public IPv4 (`associate_public_ip_address` or Elastic IP) | off | $3.65 |
| Detailed monitoring | off | ~$2.10 |
| `t4g.micro` instead of `t3.micro` | — | $6.13 |
| **Total (defaults)** | | **≈ $8.40** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- If you set `disable_api_termination = true`, set it back to `false` and apply before destroying.
- The root volume is deleted with the instance; snapshot it first if you need the data.

## Security notes

- No SSH key and no port 22 by default: use SSM Session Manager (audited in CloudTrail, no open inbound port).
- IMDSv2 is required with a hop limit of 1, so containers on the host cannot reach the instance credentials.
- The root volume is always encrypted; pass `kms_key_arn` for a customer-managed key.
- The demo page is plain HTTP. In production put the instance in a private subnet behind `networking/alb` with HTTPS, use the app security group (reachable from the ALB only) and turn on `disable_api_termination`.
- Keep `security_group_ids` tight: never open 22 to `0.0.0.0/0`. If you need SSH, use the bastion security group from `foundation/security-groups`.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| nginx page never appears, `cloud-init` log shows apt/dnf timeouts | No outbound internet from the subnet | Public subnet + `associate_public_ip_address = true`, or enable the NAT Gateway in `foundation/vpc`. Check `/var/log/cloud-init-output.log` |
| `TargetNotConnected` from `aws ssm start-session` | SSM agent cannot reach the SSM endpoints | Outbound internet or the `ssm`, `ssmmessages`, `ec2messages` interface endpoints; wait ~2 min after boot |
| `InvalidParameterValue: ... architecture` | `ami_id` architecture does not match `instance_type` | Use an AMI built for the instance architecture, or leave `ami_id` null |
| `ParameterNotFound` on the SSM AMI parameter | Region without that public parameter, or no `ssm:GetParameter` permission | Pin `ami_id`, or grant `ssm:GetParameter` on `arn:aws:ssm:*::parameter/aws/service/*` |
| `Unsupported: The requested configuration is currently not supported` | Instance type not offered in that AZ | Use another subnet (AZ) or instance type |
| `OperationNotPermitted ... disableApiTermination` on destroy | Termination protection is on | `disable_api_termination = false`, apply, then destroy |
