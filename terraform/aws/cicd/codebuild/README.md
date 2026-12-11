# AWS — CodeBuild Docker image build (`cicd/codebuild`)

A CodeBuild project on the Linux standard image in privileged mode that builds a Docker image and pushes it to an ECR repository, with a least-privilege service role, CloudWatch logs, local or S3 caching and a sample `buildspec.yml`.

## What this creates

- **CodeBuild project** `<project>-<env>-<name>`: `aws/codebuild/standard:7.0`, `BUILD_GENERAL1_SMALL`, privileged mode (Docker daemon), 30-minute timeout. Source and artifacts come from **CodePipeline** by default (`source_type = "GITHUB"` for stand-alone builds).
- **Environment variables** for the buildspec: `ECR_REPOSITORY_URL`, `ECR_REGISTRY`, `CONTAINER_NAME`, `DOCKERFILE_PATH`, plus your plain and Parameter Store variables.
- **Service role** `<project>-<env>-<name>-codebuild`: write its own log group, log in to ECR and push/pull **only the given repository**, read only the listed SSM parameters, optional cache bucket, GitHub connection and VPC ENI permissions.
- **Log group** `/aws/codebuild/<project-name>` (14 days).
- **Cache**: local Docker layer + source cache (free) or an S3 bucket with `enable_s3_cache` (encrypted, private, TLS-only, expires after 14 days).
- **Sample `buildspec.yml`** (copy into your application repository): build, tag with the short commit SHA and `latest`, push, write `imagedefinitions.json` (ECS deploy) and `imageDetail.json` (CodeDeploy blue/green).

## Architecture

```mermaid
flowchart LR
  src[CodePipeline source<br/>or GitHub] --> cb[CodeBuild project<br/>standard image, privileged]
  cb -->|docker push :sha, :latest| ecr[(ECR repository)]
  cb -->|imagedefinitions.json<br/>imageDetail.json| art[(Pipeline artifacts)]
  cb --> logs[(CloudWatch Logs)]
  ssm[SSM parameters<br/>optional] -.-> cb
  cache[(S3 cache<br/>optional)] -.-> cb
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with CodeBuild, IAM (role), CloudWatch Logs and S3 permissions.
- **ECR repository** from `terraform/aws/storage/ecr` (apply first).
- For pipelines: apply this folder, then `terraform/aws/cicd/codepipeline` with this project's name and role name.
- A `Dockerfile` and the sample `buildspec.yml` at the root of the application repository.
- Optional: build-time secrets in `terraform/aws/security/ssm-parameter-store`; a VPC from `terraform/aws/foundation/vpc` (private subnets with NAT or endpoints) for VPC builds.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `ecr_repository_url` | ECR repository URL the image is pushed to, e.g. 111122223333.dkr.ecr.us-east-1.amazonaws.com/acme-dev-app. From storage/ecr: terraform output -json repository_urls. | `string` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `additional_policy_arns` | Extra IAM policies for the build role (e.g. to run integration tests against other services). | `list(string)` | `[]` | no |
| `build_image` | CodeBuild image. aws/codebuild/standard:7.0 is the Ubuntu standard image with Docker; check the CodeBuild docs for newer versions. | `string` | `"aws/codebuild/standard:7.0"` | no |
| `build_timeout_minutes` | Build timeout in minutes (5-2160). | `number` | `30` | no |
| `buildspec` | Buildspec path in the repository or inline YAML. Null = buildspec.yml at the repository root (copy the sample from this folder). | `string` | `null` | no |
| `compute_type` | Build host size: BUILD_GENERAL1_SMALL (3 GB, 2 vCPU), _MEDIUM (7 GB, 4 vCPU), _LARGE (15 GB, 8 vCPU). | `string` | `"BUILD_GENERAL1_SMALL"` | no |
| `container_name` | Container name written to imagedefinitions.json for ECS deployments (compute/ecs: terraform output -raw container_name). | `string` | `"app"` | no |
| `dockerfile_path` | Path of the Dockerfile in the repository (DOCKERFILE_PATH in the build). | `string` | `"Dockerfile"` | no |
| `enable_s3_cache` | Use an S3 bucket as build cache (shared by all build hosts). false = LOCAL Docker layer and source cache (free, only reused when the same host is warm). | `bool` | `false` | no |
| `encryption_key_arn` | KMS key ARN for build artifacts. Null = AWS-managed aws/s3 key. | `string` | `null` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `environment_type` | LINUX_CONTAINER (x86_64) or ARM_CONTAINER (Graviton, needs an aarch64 image such as aws/codebuild/amazonlinux-aarch64-standard:3.0). | `string` | `"LINUX_CONTAINER"` | no |
| `environment_variables` | Extra plain-text environment variables. Never put secrets here; use parameter_store_variables. | `map(string)` | `{}` | no |
| `github_connection_arn` | GITHUB only: CodeConnections (CodeStar) connection ARN used to clone private repositories. From cicd/codepipeline: terraform output -raw connection_arn. Null = public repository or credentials imported into CodeBuild. | `string` | `null` | no |
| `log_kms_key_arn` | KMS key ARN for the build log group (key policy must allow logs.&lt;region&gt;.amazonaws.com). Null = AWS-owned key. | `string` | `null` | no |
| `log_retention_days` | Build log retention in days. | `number` | `14` | no |
| `name` | Build project role, used in its name: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"docker-build"` | no |
| `parameter_store_variables` | Environment variables read from SSM Parameter Store at build time: { VAR_NAME = "/acme/dev/app/api-key" }. The role gets ssm:GetParameters on exactly these names (security/ssm-parameter-store). | `map(string)` | `{}` | no |
| `privileged_mode` | Run the Docker daemon inside the build container (required for docker build). | `bool` | `true` | no |
| `queued_timeout_minutes` | Minutes a build may wait in the queue (5-480). | `number` | `60` | no |
| `region` | AWS region to create the build project in. | `string` | `"us-east-1"` | no |
| `s3_cache_expiration_days` | Delete S3 cache objects after N days. | `number` | `14` | no |
| `security_group_ids` | Security groups for VPC builds (outbound HTTPS needed). | `list(string)` | `[]` | no |
| `source_location` | GITHUB only: HTTPS clone URL, e.g. https://github.com/acme/app.git. | `string` | `null` | no |
| `source_type` | CODEPIPELINE (source comes from cicd/codepipeline, default) or GITHUB (the project clones source_location itself; start builds manually or add a webhook). | `string` | `"CODEPIPELINE"` | no |
| `source_version` | GITHUB only: branch, tag or commit to build by default. | `string` | `"main"` | no |
| `subnet_ids` | Private subnet IDs for VPC builds (foundation/vpc: terraform output -json private_subnet_ids). | `list(string)` | `[]` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `vpc_id` | Run builds inside this VPC. Needs private subnets with a NAT gateway or VPC endpoints (ECR, S3, Logs) to reach AWS and the internet. Null = CodeBuild-managed network. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `cache_bucket_name` | S3 cache bucket (null when enable_s3_cache = false). |
| `log_group_name` | CloudWatch log group with the build logs. |
| `project_arn` | CodeBuild project ARN. |
| `project_name` | CodeBuild project name. Input codebuild_project_name for cicd/codepipeline. |
| `service_role_arn` | Build role ARN. |
| `service_role_name` | Build role name. Input codebuild_service_role_name for cicd/codepipeline (grants it the pipeline artifact bucket). |
| `start_build_command` | AWS CLI command that starts a build (GITHUB source; CODEPIPELINE builds are started by the pipeline). |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/cicd/codebuild
cp terraform.tfvars.example terraform.tfvars   # set project, owner, ecr_repository_url
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
cp buildspec.yml /path/to/your/app/repo/        # commit it there
```

Dependency inputs:

```bash
cd ../../storage/ecr && terraform output -json repository_urls     # -> ecr_repository_url
cd ../../compute/ecs && terraform output -raw container_name       # -> container_name
cd ../codepipeline && terraform output -raw connection_arn         # -> github_connection_arn (GITHUB source)
```

Hand-off to the pipeline:

```bash
terraform output -raw project_name        # -> codebuild_project_name in cicd/codepipeline
terraform output -raw service_role_name   # -> codebuild_service_role_name in cicd/codepipeline
```

Stand-alone build (GITHUB source) and logs:

```bash
eval "$(terraform output -raw start_build_command)"
aws logs tail "$(terraform output -raw log_group_name)" --follow
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Build minutes, `BUILD_GENERAL1_SMALL` Linux | on | $0.005 per minute (first 100 minutes/month free) |
| Example: 60 builds × 5 minutes | | ≈ $1.00 after the free tier |
| `BUILD_GENERAL1_MEDIUM` / `_LARGE` | off | $0.01 / $0.02 per minute |
| Build logs | on | $0.50 per GB ingested |
| S3 cache (`enable_s3_cache`) | off | ≈ $0.02 per GB-month + requests |
| ECR storage of pushed images | — | Billed in `storage/ecr` ($0.10 per GB-month) |
| **Total (defaults, light use)** | | **≈ $0–2** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroy `cicd/codepipeline` first if it references this project.
- The S3 cache bucket is deleted with its content (cache is disposable). Pushed images stay in ECR.

## Security notes

- The role can push only to the given repository, read only the listed parameters and write only its own log group.
- Secrets reach builds through Parameter Store variables, never through plain environment variables or the buildspec.
- Privileged mode gives the build container root on its host; build only trusted code (protected branches, no builds of forks' pull requests).
- For production: pin `build_image` to a current version, use immutable ECR tags with image scanning (`storage/ecr`), sign images, and consider VPC builds with VPC endpoints.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `Cannot connect to the Docker daemon` | Privileged mode off | `privileged_mode = true` |
| `denied: User ... is not authorized to perform: ecr:InitiateLayerUpload` | Pushing to another repository than `ecr_repository_url` | Use the configured URL, or change the variable and apply |
| `YAML_FILE_ERROR: stat .../buildspec.yml: no such file` | Buildspec not in the repository | Copy the sample to the repository root or set `buildspec` |
| `CLIENT_ERROR: no matching artifact paths found` | The build did not produce `imagedefinitions.json` (failed earlier) | Check the build log for the first error |
| `toomanyrequests: You have reached your pull rate limit` | Base image pulled anonymously from Docker Hub | Use ECR Public / a pull-through cache, or log in to Docker Hub with a Parameter Store token |
| VPC builds hang on `DOWNLOAD_SOURCE` | No route to the internet / AWS endpoints | Private subnets need a NAT gateway or ECR, S3 and Logs endpoints |
