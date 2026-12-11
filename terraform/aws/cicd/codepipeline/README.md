# AWS — CodePipeline V2 (`cicd/codepipeline`)

A CodePipeline (V2) that runs on every push to a GitHub branch: **Source** (GitHub through a CodeConnections connection) → **Build** (your CodeBuild project) → optional **Manual approval** → **Deploy** to ECS (rolling), EC2/Auto Scaling (CodeDeploy in-place) or ECS blue/green (CodeDeploy). Includes an encrypted artifact bucket and a least-privilege pipeline role.

## What this creates

- **GitHub connection** `<project>-<env>-github` (`aws_codestarconnections_connection`, provider GitHub), or reuse `connection_arn`. **Must be approved once in the console.**
- **Pipeline** `<project>-<env>-<name>`, type **V2**, execution mode `SUPERSEDED`, with a push trigger on `branch` (optionally limited to `trigger_file_paths`):
  1. **Source** — `CodeStarSourceConnection`, `<github_owner>/<github_repository>@<branch>`;
  2. **Build** — CodeBuild project `codebuild_project_name` (from `cicd/codebuild`);
  3. **Approval** — manual, optional SNS notification (`enable_manual_approval`);
  4. **Deploy** by `deploy_target`: `ecs` (ECS standard action with `imagedefinitions.json`), `codedeploy-ec2` (CodeDeploy, `appspec.yml`), `codedeploy-ecs` (CodeDeployToECS with `taskdef.json`, `appspec.yaml`, `imageDetail.json`) or `none`.
- **Artifact bucket** `<pipeline>-artifacts-<suffix>`: private, ACLs disabled, versioned, SSE-S3 or SSE-KMS (`kms_key_arn`), TLS-only, artifacts expire after 30 days.
- **Pipeline role** limited to: the artifact bucket, the connection, the one CodeBuild project, the one CodeDeploy application/group or ECS service, and `iam:PassRole` only for the listed ECS task roles.
- **Inline policy on the CodeBuild role** (when `codebuild_service_role_name` is set) so builds can read and write this pipeline's artifacts.

## Architecture

```mermaid
flowchart LR
  gh[GitHub repo<br/>push to branch] -->|CodeConnections| src[Source]
  src --> build[Build<br/>cicd/codebuild]
  build -->|image| ecr[(ECR)]
  build --> appr{Manual approval<br/>optional}
  appr --> dep[Deploy]
  dep -->|ecs| ecs[ECS service rolling]
  dep -->|codedeploy-ec2| cd1[CodeDeploy<br/>EC2 / ASG in-place]
  dep -->|codedeploy-ecs| cd2[CodeDeploy<br/>ECS blue/green]
  src & build & dep --- s3[(Artifact bucket<br/>encrypted)]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with CodePipeline, CodeConnections, S3, IAM and (for the deploy target) CodeDeploy/ECS permissions.
- Apply first:
  - `terraform/aws/storage/ecr` (image repository) and `terraform/aws/cicd/codebuild` with `source_type = "CODEPIPELINE"`;
  - the deploy target: `terraform/aws/compute/ecs` (`ecs`), or `terraform/aws/cicd/codedeploy` with `compute/asg`/`compute/ec2` (`codedeploy-ec2`) or `compute/ecs` with `deployment_controller = "CODE_DEPLOY"` (`codedeploy-ecs`).
- In the application repository: `Dockerfile`, `buildspec.yml` (sample in `cicd/codebuild`) and, for CodeDeploy, the `appspec` files from `cicd/codedeploy/appspec/`.
- Permission to install the **AWS Connector for GitHub** app on the GitHub user or organization.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `codebuild_project_name` | CodeBuild project of the Build stage (cicd/codebuild: terraform output -raw project_name). It must use source_type = CODEPIPELINE. | `string` | n/a | yes |
| `github_owner` | GitHub user or organization that owns the repository. | `string` | n/a | yes |
| `github_repository` | Repository name (without the owner). | `string` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `approval_sns_topic_arn` | SNS topic notified when an approval is waiting (messaging/sns: terraform output -raw topic_arn). | `string` | `null` | no |
| `artifact_expiration_days` | Delete pipeline artifacts after N days. | `number` | `30` | no |
| `branch` | Branch that triggers the pipeline and is deployed. | `string` | `"main"` | no |
| `codebuild_service_role_name` | Role of that CodeBuild project (cicd/codebuild: terraform output -raw service_role_name). An inline policy for this pipeline's artifact bucket is added to it. Null = grant it yourself. | `string` | `null` | no |
| `codedeploy_application_name` | deploy_target = codedeploy-*: CodeDeploy application (cicd/codedeploy: ec2_application_name or ecs_application_name). | `string` | `null` | no |
| `codedeploy_deployment_group_name` | deploy_target = codedeploy-*: deployment group (cicd/codedeploy: ec2_deployment_group_name or ecs_deployment_group_name). | `string` | `null` | no |
| `connection_arn` | Existing CodeConnections / CodeStar connection ARN, used when create_connection = false. | `string` | `null` | no |
| `create_connection` | Create a GitHub connection (approve it once in the console). false = reuse connection_arn. | `bool` | `true` | no |
| `deploy_target` | Deploy stage: ecs (rolling update of an ECS service from imagedefinitions.json), codedeploy-ec2 (in-place to EC2/ASG via cicd/codedeploy), codedeploy-ecs (ECS blue/green via cicd/codedeploy) or none (build only). | `string` | `"ecs"` | no |
| `ecs_cluster_name` | deploy_target = ecs: cluster name (compute/ecs: terraform output -raw cluster_name). | `string` | `null` | no |
| `ecs_pass_role_arns` | ECS deploys: task and execution role ARNs the pipeline may pass when it registers a new task definition (compute/ecs: task_role_arn, execution_role_arn). | `list(string)` | `[]` | no |
| `ecs_service_name` | deploy_target = ecs: service name (compute/ecs: terraform output -raw service_name). | `string` | `null` | no |
| `enable_manual_approval` | Add a manual approval stage between Build and Deploy. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `execution_mode` | SUPERSEDED (newer runs replace waiting ones), QUEUED (every run in order) or PARALLEL. | `string` | `"SUPERSEDED"` | no |
| `force_destroy` | Let terraform destroy delete the artifact bucket with its content (artifacts are reproducible). | `bool` | `true` | no |
| `kms_key_arn` | Customer-managed KMS key ARN for artifacts (bucket default and artifact store). The pipeline and CodeBuild roles get permission here; the key policy must allow this account's IAM (security/kms default). Null = aws/s3. | `string` | `null` | no |
| `name` | Pipeline role, used in its name: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"app"` | no |
| `region` | AWS region of the pipeline, the CodeBuild project and the deploy targets. | `string` | `"us-east-1"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `trigger_file_paths` | Only start the pipeline when a push changes these paths (glob patterns, e.g. ["src/**", "Dockerfile"]). Empty = every push to the branch. | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
|------|-------------|
| `artifact_bucket_arn` | Artifact bucket ARN. |
| `artifact_bucket_name` | Artifact bucket name. EC2 instances deployed with CodeDeploy need s3:GetObject on it. |
| `connection_arn` | GitHub connection ARN (also usable as github_connection_arn in cicd/codebuild). |
| `connection_status` | Status of the connection created here: PENDING until approved in the console, then AVAILABLE (null when reusing connection_arn). |
| `pipeline_arn` | Pipeline ARN. |
| `pipeline_name` | Pipeline name. |
| `pipeline_role_arn` | Pipeline service role ARN. |
| `pipeline_url` | Console URL of the pipeline. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/cicd/codepipeline
cp terraform.tfvars.example terraform.tfvars   # set project, owner, repository, build and deploy inputs
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

**Approve the GitHub connection (one time):** the connection is created in status `PENDING` and the first pipeline run fails until it is approved.

1. Open *Developer Tools → Settings → Connections* in the AWS console (same region), select `<project>-<env>-github`, click **Update pending connection**.
2. Sign in to GitHub, install or choose the **AWS Connector for GitHub** app and grant it access to the repository.
3. Check: `terraform refresh` then `terraform output connection_status` shows `AVAILABLE`.
4. Start the first run: `aws codepipeline start-pipeline-execution --name "$(terraform output -raw pipeline_name)"` (later runs start on every push to `branch`).

Collect the inputs:

```bash
cd ../codebuild && terraform output -raw project_name          # -> codebuild_project_name
terraform output -raw service_role_name                        # -> codebuild_service_role_name
cd ../../compute/ecs && terraform output -raw cluster_name     # -> ecs_cluster_name
terraform output -raw service_name                             # -> ecs_service_name
terraform output -raw task_role_arn; terraform output -raw execution_role_arn   # -> ecs_pass_role_arns
cd ../../cicd/codedeploy && terraform output -raw ec2_application_name           # -> codedeploy_application_name
terraform output -raw ec2_deployment_group_name                                  # -> codedeploy_deployment_group_name
cd ../../messaging/sns && terraform output -raw topic_arn      # -> approval_sns_topic_arn
```

EC2 targets (`codedeploy-ec2`): the instance role must be allowed `s3:GetObject` on `terraform output -raw artifact_bucket_arn`/*.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| CodePipeline V2 | on | $0.002 per action execution minute (first 100 minutes/month free) |
| Example: 60 runs × ~8 action minutes | | ≈ $0.80 after the free tier |
| GitHub connection | on | $0 |
| Artifact bucket | on | Cents (artifacts expire after 30 days) |
| CodeBuild minutes | — | Billed in `cicd/codebuild` |
| Customer-managed key (`kms_key_arn`) | off | $1 per key + requests |
| **Total (defaults, light use)** | | **≈ $0–1** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- The artifact bucket is emptied and deleted (`force_destroy = true`).
- The connection is deleted; GitHub keeps the AWS Connector app installation (remove it in GitHub settings if no other connection uses it).
- The inline policy added to the CodeBuild role is removed. Destroy this folder before `cicd/codebuild` and `cicd/codedeploy`.

## Security notes

- The pipeline role reaches only this pipeline's bucket, connection, build project and deploy target; `iam:PassRole` is limited to the listed task roles and to ECS.
- Artifacts are private, encrypted, TLS-only and short-lived.
- The connection grants AWS access only to the repositories you select in the GitHub app.
- For production: `enable_manual_approval = true` with an SNS topic, a customer-managed key, branch protection in GitHub (the pipeline deploys whatever reaches `branch`), and separate pipelines (and accounts) per environment.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Source stage: `Connection ... is not available` / `PENDING` | Connection not approved | Approve it in the console (see Usage) |
| Source stage: `Could not access the repository` | GitHub app not granted access to the repository | Edit the AWS Connector app in GitHub and add the repository |
| Build stage: `AccessDenied` on `s3:GetObject` / `PutObject` | CodeBuild role lacks the artifact bucket | Set `codebuild_service_role_name` and apply |
| Build stage: `ProjectName ... does not exist` or source type error | Wrong project or project not using `CODEPIPELINE` source | Check `codebuild_project_name`; `source_type = "CODEPIPELINE"` in `cicd/codebuild` |
| Deploy (ECS): `Exception while trying to read the image artifact file` | `imagedefinitions.json` missing from the build output | Use the sample buildspec (writes it) |
| Deploy (ECS): `iam:PassRole` denied | Task/execution role not in `ecs_pass_role_arns` | Add both role ARNs |
| Deploy (CodeDeploy EC2): instances fail to download the revision | Instance role cannot read the artifact bucket | Allow `s3:GetObject` on the bucket in the instance role |
