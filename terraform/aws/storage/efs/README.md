# AWS — EFS file system (`storage/efs`)

An encrypted Amazon EFS file system with a mount target in each private subnet, a POSIX access point, lifecycle management to Infrequent Access, a TLS-only file system policy, and a toggle for automatic backups.

## What this creates

- **EFS file system** `<project>-<env>-<name>`: encrypted at rest (`aws/elasticfilesystem` key or `kms_key_arn`), General Purpose performance, Bursting throughput (Elastic / Provisioned via `throughput_mode`).
- **Lifecycle management**: files not read for 30 days move to Infrequent Access and come back to Standard on first access. Archive tier optional (`transition_to_archive`, Elastic throughput only).
- **Mount targets**, one per subnet in `subnet_ids` (one per AZ), using the EFS security group.
- **Access point** `app` on `/app` (owner and POSIX user 1000:1000, mode 0755), more via `access_points`.
- **File system policy**: clients may mount and write only through a mount target, every connection must use TLS, and root access is off unless `allow_root_access = true`.
- **Backup policy**: automatic backups (AWS Backup default plan) off by default, `enable_backup = true` turns them on.

## Architecture

```mermaid
flowchart LR
  subgraph vpc[VPC private subnets]
    c1[EC2 / ECS / EKS<br/>AZ a] -->|NFS 2049, TLS| mt1[Mount target AZ a]
    c2[EC2 / ECS / EKS<br/>AZ b] -->|NFS 2049, TLS| mt2[Mount target AZ b]
  end
  mt1 --> ap[Access point /app<br/>uid 1000]
  mt2 --> ap
  ap --> fs[(EFS file system<br/>encrypted)]
  fs -->|30 days unused| ia[(Infrequent Access)]
  fs -. enable_backup .-> backup[(AWS Backup)]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with EFS permissions (plus KMS for a customer-managed key).
- Apply first: `terraform/aws/foundation/vpc` (`private_subnet_ids`) and `terraform/aws/foundation/security-groups` (`efs_security_group_id`, which accepts NFS 2049 from the app security group).
- Clients need [amazon-efs-utils](https://docs.aws.amazon.com/efs/latest/ug/installing-amazon-efs-utils.html) for TLS mounts (`sudo apt-get install amazon-efs-utils` or `sudo dnf install amazon-efs-utils`).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `security_group_ids` | Security groups of the mount targets (NFS 2049 from the clients). From foundation/security-groups: terraform output -raw efs_security_group_id | `list(string)` | n/a | yes |
| `subnet_ids` | Private subnets for the mount targets, at most one per AZ. From foundation/vpc: terraform output -json private_subnet_ids | `list(string)` | n/a | yes |
| `access_points` | Access points: each one pins clients to path (created with owner posix_uid:posix_gid and permissions) and runs every file operation as that POSIX user. | `map(object({ path = string posix_uid = optional(number, 1000) posix_gid = optional(number, 1000) secondary_gids = optional(list(number), []) permissions = optional(string, "0755") }))` | `{ app = { path = "/app" } }` | no |
| `allow_root_access` | Let NFS clients act as root (elasticfilesystem:ClientRootAccess). Off = root is squashed to nfsnobody; access points do not need it. | `bool` | `false` | no |
| `enable_backup` | Turn on EFS automatic backups (AWS Backup default plan: daily, 35-day retention). Billed per GB of backup storage. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `kms_key_arn` | Customer-managed KMS key for encryption at rest. Null = the AWS-managed aws/elasticfilesystem key. From security/kms: terraform output -raw key_arn | `string` | `null` | no |
| `name` | File system role, used in its Name tag: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"shared"` | no |
| `performance_mode` | generalPurpose (lowest latency, right for almost everything) or maxIO (legacy, higher latency). | `string` | `"generalPurpose"` | no |
| `provisioned_throughput_in_mibps` | Throughput in MiB/s when throughput_mode = provisioned. | `number` | `null` | no |
| `region` | AWS region to create the file system in. | `string` | `"us-east-1"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `throughput_mode` | bursting (scales with stored size, no extra charge), elastic (pay per GB transferred, best for spiky loads) or provisioned. | `string` | `"bursting"` | no |
| `transition_to_archive` | Move files not accessed for this long to Archive (needs throughput_mode = elastic). Null = never. | `string` | `null` | no |
| `transition_to_ia` | Move files not accessed for this long to Infrequent Access. Null = never. | `string` | `"AFTER_30_DAYS"` | no |
| `transition_to_primary_storage_class` | Move a file back to Standard on its first access (AFTER_1_ACCESS). Null = it stays in IA. | `string` | `"AFTER_1_ACCESS"` | no |

## Outputs

| Name | Description |
|------|-------------|
| `access_point_arns` | Access point ARNs by access point key, for IAM conditions. |
| `access_point_ids` | Access point IDs (fsap-...) by access point key. |
| `dns_name` | DNS name of the file system (resolves to the mount target in the client's AZ). |
| `file_system_arn` | EFS file system ARN, for IAM policies. |
| `file_system_id` | EFS file system ID (fs-...). Input for ECS / EKS volumes. |
| `mount_commands` | Mount command (amazon-efs-utils, TLS) per access point. |
| `mount_target_ids` | Mount target IDs by subnet ID. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/storage/efs
cp terraform.tfvars.example terraform.tfvars   # set project, owner, subnet_ids, security_group_ids
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the inputs from the other folders:

```bash
cd ../../foundation/vpc && terraform output -json private_subnet_ids
cd ../security-groups   && terraform output -raw efs_security_group_id
```

Mount it on an instance that uses the app security group (TLS through the access point):

```bash
terraform output -json mount_commands
sudo mkdir -p /mnt/efs/app
sudo mount -t efs -o tls,accesspoint=<fsap-id> <fs-id>:/ /mnt/efs/app
# persistent: <fs-id>:/ /mnt/efs/app efs _netdev,tls,accesspoint=<fsap-id> 0 0   in /etc/fstab
```

ECS task definition volume: `efs_volume_configuration { file_system_id = <fs-id>, transit_encryption = "ENABLED", authorization_config { access_point_id = <fsap-id>, iam = "ENABLED" } }`. EKS: install the EFS CSI driver add-on and use `file_system_id` in a StorageClass.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Standard storage | on | $0.30 per GB |
| Infrequent Access storage (after 30 days) | on | $0.016 per GB, + $0.01 per GB read |
| Archive storage (`transition_to_archive`) | off | $0.008 per GB, + $0.03 per GB read |
| Bursting throughput | on | $0 (included with storage) |
| Elastic throughput (`throughput_mode = "elastic"`) | off | $0.03 per GB read, $0.06 per GB written |
| Automatic backups (`enable_backup`) | off | $0.05 per GB-month warm backup storage |
| Mount targets | on | $0 |
| **Total (defaults, 5 GB)** | | **≈ $1.50** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Unmount the file system on every client first; destroying mount targets under active mounts leaves clients hanging on NFS.
- All files are deleted with the file system. Backups made with `enable_backup = true` stay in the AWS Backup vault `aws/efs/automatic-backup-vault` until they expire (35 days) or are deleted by hand.

## Security notes

- Encrypted at rest; the file system policy denies any connection without TLS, so plain `mount -t nfs4` is refused.
- Clients can only mount through a mount target, and the mount targets accept NFS only from the security groups allowed by `efs_security_group_id`.
- Root is squashed (`allow_root_access = false`); access points run every operation as a fixed POSIX user and confine clients to their directory.
- For production: `enable_backup = true`, a customer-managed key (`kms_key_arn`), and IAM authorization on clients (`-o tls,iam`) with IAM policies that allow `elasticfilesystem:ClientMount` only on the access point ARN.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `MountTargetConflict: mount target already exists in this AZ` | Two subnets in `subnet_ids` share an AZ | Pass at most one subnet per AZ |
| `mount.nfs4: access denied by server` | Plain NFS without TLS (denied by the policy), or root access without `allow_root_access` | Mount with `-t efs -o tls` and an access point |
| `mount.nfs4: Connection timed out` | Security group does not allow 2049 from the client | Attach the app security group to the client, or allow it in `efs_security_group_id` |
| `Failed to resolve "fs-....efs.<region>.amazonaws.com"` | VPC DNS hostnames off, or no mount target in the client's AZ | Enable DNS support/hostnames in the VPC; add a subnet in that AZ |
| `Permission denied` writing files | Writing outside the access point user's permissions | Write as the access point user, or change `posix_uid`/`permissions` |
| `transition_to_archive needs throughput_mode = elastic` | Archive tier with bursting/provisioned throughput | Set `throughput_mode = "elastic"` or drop the archive transition |
