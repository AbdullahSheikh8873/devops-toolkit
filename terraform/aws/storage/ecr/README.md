# AWS — ECR repositories (`storage/ecr`)

Private Amazon ECR repositories created from a list, with scan on push, immutable tags, encryption, a lifecycle policy that keeps storage small, and optional pull access for other AWS accounts.

## What this creates

- **ECR repositories** `<project>-<env>/<name>` for every entry in `repository_names` (default `app`).
- **Immutable tags** (`enable_immutable_tags`, on by default); `immutable_tag_exclusions` keeps chosen tags such as `latest` mutable.
- **Basic scanning on push** (free CVE scan of OS packages).
- **Encryption** with AES256, or a customer-managed KMS key (`kms_key_arn`).
- **Lifecycle policy** on each repository: untagged images expire after 7 days, and only the last 30 images are kept.
- Optional **repository policy** letting `pull_account_ids` pull images (cross-account deployments).

## Architecture

```mermaid
flowchart LR
  ci[CI: CodeBuild / GitHub Actions] -->|docker push| repo[(ECR repository<br/>immutable tags<br/>scan on push)]
  repo --> scan[Basic scan<br/>findings]
  repo -->|docker pull| run[ECS / EKS / EC2]
  other[Other AWS account] -. pull_account_ids .-> repo
  lc[Lifecycle policy<br/>untagged 7d, keep 30] --> repo
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, Docker, credentials with ECR permissions.
- No other folder is required. Optional: a customer-managed key from `terraform/aws/security/kms` (Phase 4).
- Private subnets without a NAT Gateway need the ECR interface endpoints (`ecr.api`, `ecr.dkr`) from `terraform/aws/foundation/vpc` to pull images.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `enable_immutable_tags` | Make image tags immutable: a pushed tag can never point to another image. Push unique tags (git SHA, version). | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `force_delete` | Let terraform destroy delete repositories that still contain images. Set false in production. | `bool` | `true` | no |
| `immutable_tag_exclusions` | Tag wildcards that stay mutable while every other tag is immutable, e.g. ["latest", "dev-*"]. Only used with enable_immutable_tags. | `list(string)` | `[]` | no |
| `kms_key_arn` | Customer-managed KMS key for image encryption. Null = AES256 (S3-managed keys). Fixed at creation: changing it replaces the repositories. From security/kms: terraform output -raw key_arn | `string` | `null` | no |
| `max_image_count` | Keep only the most recent N images per repository (tagged or not); older ones expire. | `number` | `30` | no |
| `pull_account_ids` | Other AWS account IDs allowed to pull from every repository (e.g. prod pulling images built in a tools account). Empty = no repository policy. | `list(string)` | `[]` | no |
| `region` | AWS region to create the repositories in. | `string` | `"us-east-1"` | no |
| `repository_names` | Repositories to create, each as &lt;project&gt;-&lt;env&gt;/&lt;name&gt; (e.g. acme-dev/api). | `list(string)` | `["app"]` | no |
| `scan_on_push` | Run ECR basic vulnerability scanning on every push (free). | `bool` | `true` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `untagged_image_expiry_days` | Expire untagged images (left behind by re-pushed tags and multi-arch builds) this many days after push. | `number` | `7` | no |

## Outputs

| Name | Description |
|------|-------------|
| `docker_login_command` | Command that logs Docker in to this registry. |
| `registry_id` | Registry ID (the AWS account ID). |
| `registry_url` | Registry host name, for docker login. |
| `repository_arns` | Repository ARNs by name, for IAM policies. |
| `repository_names` | Full repository names by short name. |
| `repository_urls` | Repository URLs by name (&lt;account&gt;.dkr.ecr.&lt;region&gt;.amazonaws.com/&lt;project&gt;-&lt;env&gt;/&lt;name&gt;). Input ecr_repository_url for cicd/codebuild, container_image base for compute/ecs. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/storage/ecr
cp terraform.tfvars.example terraform.tfvars   # set project, owner, repository_names
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Build, push and check the scan:

```bash
eval "$(terraform output -raw docker_login_command)"
REPO=$(terraform output -json repository_urls | jq -r '.app')
docker build -t "$REPO:$(git rev-parse --short HEAD)" .
docker push "$REPO:$(git rev-parse --short HEAD)"
aws ecr describe-image-scan-findings --repository-name "$(terraform output -json repository_names | jq -r '.app')" \
  --image-id imageTag="$(git rev-parse --short HEAD)"
```

Use the repository in other folders:

```bash
terraform output -json repository_urls   # -> compute/ecs container_image, cicd/codebuild ecr_repository_url
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Storage | on | $0.10 per GB (500 MB/month free for 12 months) |
| Basic scanning on push | on | $0 |
| Data transfer to ECS/EKS/EC2 in the same region | on | $0 |
| Data transfer out to the internet / other regions | - | $0.09 per GB (internet), $0.02 per GB (cross-region) |
| Enhanced scanning (Amazon Inspector, not in this folder) | off | $0.09 per image scanned on push |
| **Total (defaults, 2 GB of images)** | | **≈ $0.20** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- With `force_delete = true` (default) repositories are deleted with their images. With `false`, delete the images first: `aws ecr batch-delete-image --repository-name <name> --image-ids "$(aws ecr list-images --repository-name <name> --query imageIds --output json)"`.
- Services still pulling from these repositories (ECS, EKS) fail to start new tasks afterwards.

## Security notes

- Repositories are private; only IAM principals in this account (and `pull_account_ids`, pull only) can use them.
- Immutable tags stop a tag from being silently re-pointed to a different image; deploy by digest or unique tag.
- Basic scanning reports OS package CVEs on every push. For language-package CVEs and continuous re-scanning, turn on Amazon Inspector enhanced scanning at registry level (`aws_ecr_registry_scanning_configuration`).
- For production: `force_delete = false`, a customer-managed key, pull-through cache rules for public base images, and image signing (AWS Signer / Notation) with a verification policy in the cluster.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `ImageTagAlreadyExistsException` | Pushing an existing tag to an immutable repository | Push a new tag (git SHA / version), or add the tag to `immutable_tag_exclusions` |
| `no basic auth credentials` / `401 Unauthorized` | Docker not logged in, or token older than 12 hours | Run `docker_login_command` again |
| `RepositoryNotEmptyException` on destroy | `force_delete = false` with images left | Delete the images or set `force_delete = true` and apply |
| `CannotPullContainerError ... i/o timeout` in ECS | Private subnets cannot reach ECR | NAT Gateway or ECR + S3 VPC endpoints in `foundation/vpc` |
| `AccessDeniedException` from another account | Account not in `pull_account_ids`, or its IAM role lacks `ecr:GetAuthorizationToken` | Add the account here and give the puller role ECR read permissions in its account |
| `InvalidParameterException: Invalid repository name` | Uppercase or unsupported characters | Use lowercase names with `. _ - /` separators |
