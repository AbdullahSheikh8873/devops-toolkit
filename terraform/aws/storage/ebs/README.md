# AWS — EBS volume (`storage/ebs`)

A standalone, encrypted gp3 EBS volume with configurable IOPS and throughput, an optional attachment to an EC2 instance, and scheduled snapshots through an Amazon Data Lifecycle Manager (DLM) policy.

## What this creates

- **gp3 EBS volume** `<project>-<env>-<name>` (10 GiB, 3000 IOPS, 125 MiB/s by default: the free gp3 baseline), always encrypted with the `aws/ebs` key or `kms_key_arn`.
- Optional **volume attachment** to `instance_id` as `/dev/sdf`. The volume is created in the instance's AZ, so no AZ needs to be passed.
- **Data Lifecycle Manager policy** (`enable_snapshots`, on by default): a snapshot every 24 h starting 03:00 UTC, the last 7 kept, volume tags copied to the snapshots. Targets the volume by its `SnapshotPolicy` tag.
- **IAM role** for DLM with the AWS-managed `AWSDataLifecycleManagerServiceRole` policy, trust limited to this account.
- Optional **final snapshot** on destroy (`final_snapshot`).

## Architecture

```mermaid
flowchart LR
  ec2[EC2 instance<br/>optional] -->|/dev/sdf| vol[(gp3 volume<br/>encrypted)]
  dlm[DLM policy<br/>every 24h, keep 7] -->|by tag SnapshotPolicy| vol
  dlm --> snaps[(EBS snapshots)]
  kms[KMS key<br/>aws/ebs or CMK] -.-> vol
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with EC2, DLM and IAM permissions.
- No other folder is required for a standalone volume. To attach it: an instance from `terraform/aws/compute/ec2` (`instance_id`).
- Optional: a customer-managed key from `terraform/aws/security/kms` (Phase 4).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `availability_zone` | AZ of the volume, e.g. us-east-1a. Required when instance_id is null; ignored otherwise (the instance's AZ wins). | `string` | `null` | no |
| `device_name` | Device name exposed to the instance. On Nitro instances it shows up as /dev/nvme&lt;N&gt;n1 whatever the name. | `string` | `"/dev/sdf"` | no |
| `enable_snapshots` | Create a Data Lifecycle Manager policy that snapshots this volume on a schedule. | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `final_snapshot` | Take a snapshot when the volume is destroyed. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `instance_id` | EC2 instance to attach the volume to. Null = standalone volume. The volume is created in the instance's AZ. From compute/ec2: terraform output -raw instance_id | `string` | `null` | no |
| `iops` | Provisioned IOPS. 3000 is the free gp3 baseline; above it, at most 500 IOPS per GiB. | `number` | `3000` | no |
| `kms_key_arn` | Customer-managed KMS key for volume encryption. Null = the AWS-managed aws/ebs key. From security/kms: terraform output -raw key_arn | `string` | `null` | no |
| `name` | Volume role, used in its Name tag: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"data"` | no |
| `region` | AWS region to create the volume in. | `string` | `"us-east-1"` | no |
| `size` | Volume size in GiB. | `number` | `10` | no |
| `snapshot_interval_hours` | Hours between snapshots. | `number` | `24` | no |
| `snapshot_retain_count` | Number of snapshots to keep; older ones are deleted. | `number` | `7` | no |
| `snapshot_time` | UTC start time (HH:MM) of the first snapshot each day. | `string` | `"03:00"` | no |
| `stop_instance_before_detaching` | Stop the instance before detaching the volume on destroy/replace, so a mounted filesystem is not cut off mid-write. | `bool` | `false` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `throughput` | Provisioned throughput in MiB/s. 125 is the free gp3 baseline; at most 0.25 MiB/s per provisioned IOPS. | `number` | `125` | no |

## Outputs

| Name | Description |
|------|-------------|
| `attached_instance_id` | Instance the volume is attached to (null when standalone). |
| `availability_zone` | AZ of the volume (only instances in this AZ can attach it). |
| `device_name` | Device name of the attachment (null when standalone). |
| `dlm_policy_id` | Data Lifecycle Manager policy ID (null when enable_snapshots = false). |
| `volume_arn` | EBS volume ARN. |
| `volume_id` | EBS volume ID. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/storage/ebs
cp terraform.tfvars.example terraform.tfvars   # set project, owner, and availability_zone or instance_id
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the instance from another folder:

```bash
cd ../../compute/ec2 && terraform output -raw instance_id     # -> instance_id
terraform output -raw ssm_start_session_command                # shell on the instance
```

Format and mount the volume on the instance (first time only; Nitro instances expose it as an NVMe device):

```bash
lsblk                                    # find the new 10G disk, e.g. /dev/nvme1n1
sudo mkfs -t xfs /dev/nvme1n1
sudo mkdir -p /data && sudo mount /dev/nvme1n1 /data
echo "UUID=$(sudo blkid -s UUID -o value /dev/nvme1n1) /data xfs defaults,nofail 0 2" | sudo tee -a /etc/fstab
```

Check the snapshots:

```bash
aws dlm get-lifecycle-policy --policy-id "$(terraform output -raw dlm_policy_id)"
aws ec2 describe-snapshots --owner-ids self --filters "Name=volume-id,Values=$(terraform output -raw volume_id)"
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| gp3 storage ($0.08 per GB) | 10 GiB | $0.80 |
| IOPS above 3000 ($0.005 per IOPS) | 3000 (baseline) | $0 |
| Throughput above 125 MiB/s ($0.04 per MiB/s) | 125 (baseline) | $0 |
| Snapshots ($0.05 per GB of changed blocks) | 7 kept | ~$0.10-0.50 for a lightly used 10 GiB volume |
| DLM | on | $0 |
| **Total (defaults)** | | **≈ $1-1.50** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Unmount the filesystem on the instance first (`sudo umount /data` and remove the `/etc/fstab` line), or set `stop_instance_before_detaching = true`.
- Snapshots created by DLM are **not** deleted when the policy is destroyed. List and delete them by hand:
  `aws ec2 describe-snapshots --owner-ids self --filters Name=tag:SnapshotCreator,Values=DLM`, then `aws ec2 delete-snapshot --snapshot-id <id>`.
- With `final_snapshot = true` a last snapshot is kept after destroy.

## Security notes

- The volume is always encrypted; snapshots inherit the encryption. Use a customer-managed key (`kms_key_arn`) to control who can attach the volume or share its snapshots.
- The DLM role can only be assumed by DLM in this account (`aws:SourceAccount`) and only holds the AWS-managed DLM policy.
- Snapshots are private. Never share them publicly; share encrypted snapshots with specific accounts only (requires a customer-managed key).
- For production: `final_snapshot = true`, a customer-managed key, a retention that matches your RPO, and turn on EBS encryption by default for the account (`aws ec2 enable-ebs-encryption-by-default`).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `Set availability_zone, or instance_id ...` | Neither input set | Set `availability_zone` for a standalone volume, or `instance_id` to attach |
| `InvalidVolume.ZoneMismatch` | Volume and instance in different AZs | Leave the AZ to `instance_id`; a volume cannot move AZs (snapshot and restore instead) |
| `InvalidParameterValue: Iops to volume size ratio ... is too high` | IOPS above 500 per GiB | Raise `size` or lower `iops` |
| `Error detaching volume ... VolumeInUse` / destroy hangs | Filesystem still mounted | Unmount on the instance, or set `stop_instance_before_detaching = true` |
| `InvalidParameterValue: Invalid value '/dev/sdf' for unixDevice. Attachment point /dev/sdf is already in use` | Device name already used on the instance | Pick another `device_name` (`/dev/sdg` ...) |
| Volume not visible as `/dev/sdf` | Nitro instances expose EBS as NVMe | Use `lsblk` / `nvme list`; mount by UUID |
