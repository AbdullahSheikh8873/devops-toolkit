# AWS — CodeDeploy (`cicd/codedeploy`)

CodeDeploy applications and deployment groups for both compute platforms: **EC2 / Auto Scaling in-place** deployments and **ECS blue/green** deployments behind an ALB, with a service role, automatic rollback, optional alarm-based rollback and SNS notifications, plus sample `appspec` files for each.

## What this creates

- **Service role** `<project>-<env>-codedeploy` with the AWS managed policies `AWSCodeDeployRole` (EC2) and/or `AWSCodeDeployRoleForECS` (ECS), plus `iam:PassRole` limited to your instance roles for ASGs built from launch templates.
- **EC2 / ASG** (when `ec2_deployment` is set): application `<project>-<env>-ec2` (platform `Server`) and deployment group `<project>-<env>-ec2-in-place` targeting Auto Scaling groups and/or tagged instances, `OneAtATime`, optional ALB traffic control (instances leave the target group while they update), new ASG instances get the last good revision.
- **ECS** (when `ecs_deployment` is set): application `<project>-<env>-ecs` and deployment group `<project>-<env>-ecs-blue-green`: green task set on the second target group, traffic shift on the production listener (optional test listener), blue tasks terminated 5 minutes after success.
- **Auto rollback** on deployment failure, and on alarm when `alarm_names` is set; **notifications** to `notification_topic_arn`.
- **Samples**: `appspec/ec2/appspec.yml` + lifecycle scripts (nginx demo with a health check), `appspec/ecs/appspec.yaml` + `taskdef.json`.

## Architecture

```mermaid
flowchart LR
  rev[Revision<br/>from CodePipeline / S3] --> cd{CodeDeploy}
  cd -->|in-place, one at a time| asg[ASG / tagged EC2<br/>CodeDeploy agent]
  alb1[ALB target group] -. deregister during update .- asg
  cd -->|blue/green| ecs[ECS service<br/>CODE_DEPLOY controller]
  ecs --> blue[Blue TG] & green[Green TG]
  lsn[Prod listener] -->|shift traffic| green
  alarms[CloudWatch alarms] -. stop + roll back .-> cd
  cd -. events .-> sns[SNS topic]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with CodeDeploy and IAM (role, policy attachment) permissions.
- **EC2 / ASG**: instances from `terraform/aws/compute/asg` or `terraform/aws/compute/ec2` with the **CodeDeploy agent** installed and an instance role that can read the revision bucket (the CodePipeline artifact bucket). Install the agent in user data:

  ```bash
  # Ubuntu
  apt-get install -y ruby-full wget
  wget https://aws-codedeploy-us-east-1.s3.us-east-1.amazonaws.com/latest/install && chmod +x install && ./install auto
  ```

  Optional ALB traffic control: target group from `terraform/aws/networking/alb`.
- **ECS**: a service whose `deployment_controller` is `CODE_DEPLOY`, attached to the blue target group, and a second (green) target group on the same ALB. With `terraform/aws/compute/ecs`, set `deployment_controller = "CODE_DEPLOY"` and `target_group_arn` to the blue group there (changing the controller of an existing service replaces it), and create the green target group on the same ALB.
- Optional: alarms from `terraform/aws/monitoring/cloudwatch`, topic from `terraform/aws/messaging/sns`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `alarm_names` | CloudWatch alarms that stop and roll back a deployment when they fire (up to 10), e.g. ALB 5xx from monitoring/cloudwatch: terraform output -json alarm_names. | `list(string)` | `[]` | no |
| `ec2_deployment` | In-place deployments to EC2. Targets: autoscaling_group_names (compute/asg) and/or instances matching all ec2_tag_filters (compute/ec2). target_group_name (networking/alb) takes each instance out of the load balancer while it updates. instance_role_arns: the instance roles of ASGs built from launch templates (CodeDeploy must pass them). Instances need the CodeDeploy agent. Null = no EC2 deployment group. | `object({ autoscaling_group_names = optional(list(string), []) ec2_tag_filters = optional(map(string), {}) deployment_config_name = optional(string, "CodeDeployDefault.OneAtATime") target_group_name = optional(string) instance_role_arns = optional(list(string), []) })` | `null` | no |
| `ecs_deployment` | Blue/green deployments of an ECS service. The service must use deployment_controller type CODE_DEPLOY and start on the blue target group; both target groups belong to the ALB of prod_listener_arn. ready_wait_minutes &gt; 0 stops before shifting traffic until someone continues the deployment. Null = no ECS deployment group. | `object({ cluster_name = string service_name = string prod_listener_arn = string test_listener_arn = optional(string) blue_target_group_name = string green_target_group_name = string deployment_config_name = optional(string, "CodeDeployDefault.ECSAllAtOnce") ready_wait_minutes = optional(number, 0) termination_wait_minutes = optional(number, 5) })` | `null` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `notification_topic_arn` | SNS topic for deployment start/success/failure/rollback events (messaging/sns: terraform output -raw topic_arn). Null = no notifications. | `string` | `null` | no |
| `region` | AWS region of the instances / ECS service. | `string` | `"us-east-1"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `ec2_application_name` | CodeDeploy application for EC2/ASG (null when ec2_deployment is null). Input codedeploy_application_name for cicd/codepipeline (deploy_target = codedeploy-ec2). |
| `ec2_deployment_group_name` | EC2/ASG in-place deployment group (null when ec2_deployment is null). |
| `ecs_application_name` | CodeDeploy application for ECS (null when ecs_deployment is null). Input codedeploy_application_name for cicd/codepipeline (deploy_target = codedeploy-ecs). |
| `ecs_deployment_group_name` | ECS blue/green deployment group (null when ecs_deployment is null). |
| `service_role_arn` | CodeDeploy service role ARN. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/cicd/codedeploy
cp terraform.tfvars.example terraform.tfvars   # set project, owner, ec2_deployment and/or ecs_deployment
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Collect the inputs:

```bash
cd ../../compute/asg        && terraform output -raw autoscaling_group_name   # -> ec2_deployment.autoscaling_group_names
cd ../../networking/alb     && terraform output -raw target_group_name        # -> ec2_deployment.target_group_name
cd ../../compute/ecs        && terraform output -raw cluster_name             # -> ecs_deployment.cluster_name
terraform output -raw service_name                                            # -> ecs_deployment.service_name
cd ../../monitoring/cloudwatch && terraform output -json alarm_names          # -> alarm_names
cd ../../messaging/sns      && terraform output -raw topic_arn                # -> notification_topic_arn
```

Copy the samples into your application repository:

```bash
cp -r appspec/ec2/appspec.yml appspec/ec2/scripts /path/to/app/     # EC2 / ASG
cp appspec/ecs/appspec.yaml appspec/ecs/taskdef.json /path/to/app/  # ECS: edit roles, family, log group
```

Hand-off to the pipeline (`terraform/aws/cicd/codepipeline`):

```bash
terraform output -raw ec2_application_name    # deploy_target = "codedeploy-ec2"
terraform output -raw ec2_deployment_group_name
terraform output -raw ecs_application_name    # deploy_target = "codedeploy-ecs"
terraform output -raw ecs_deployment_group_name
```

Manual deployment from S3 (EC2):

```bash
aws deploy create-deployment --application-name acme-dev-ec2 --deployment-group-name acme-dev-ec2-in-place \
  --s3-location bucket=<bucket>,key=app.zip,bundleType=zip
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| CodeDeploy to EC2 / Auto Scaling | on | $0 |
| CodeDeploy to ECS | on | $0 |
| On-premises instances | — | $0.02 per instance update |
| Extra tasks/instances during a blue/green shift | — | The green copy runs alongside blue for `termination_wait_minutes` |
| **Total (defaults)** | | **$0** (you pay for the compute being deployed) |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroy `cicd/codepipeline` first if it deploys through these groups.
- Running deployments must finish or be stopped (`aws deploy stop-deployment`) before the group can be deleted.
- An ECS service that uses the `CODE_DEPLOY` controller has no way to deploy once the deployment group is gone; set `deployment_controller = "ECS"` in `compute/ecs` (replaces the service) or destroy it.

## Security notes

- The service role uses the AWS managed CodeDeploy policies; `iam:PassRole` is limited to the listed instance roles and to EC2.
- Failed deployments roll back automatically; alarms in `alarm_names` stop a bad release before it reaches every instance or all traffic.
- The `ValidateService` hook in the EC2 sample fails the deployment if the health check does not pass.
- For production: canary or linear ECS configs (`CodeDeployDefault.ECSCanary10Percent5Minutes`), a test listener with `BeforeAllowTraffic` smoke-test hooks, `ready_wait_minutes` for manual approval of the traffic shift, and ALB 5xx alarms in `alarm_names`.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `The overall deployment failed because too many individual instances failed` / `CodeDeploy agent was not able to receive the lifecycle event` | Agent not installed or not running, or instance role cannot read the revision | Install/start `codedeploy-agent`; allow `s3:GetObject` on the artifact bucket in the instance role |
| `InvalidECSServiceException: Deployment group's ECS service must be configured for a CODE_DEPLOY deployment controller` | ECS service uses the rolling controller | Set `deployment_controller = "CODE_DEPLOY"` in `compute/ecs` (or `deployment_controller { type = "CODE_DEPLOY" }` on your own service) |
| `InvalidTargetGroupPairException` | Target groups not attached to the listener's load balancer | Both target groups must belong to the ALB of `prod_listener_arn` |
| `ApplicationStop` hook fails on first deployment | The old revision's script fails on a fresh instance | Keep `stop_server.sh` tolerant (the sample exits 0) or redeploy with `--ignore-application-stop-failures` |
| `iam:PassRole` denied during ASG deployments | ASG uses a launch template and the instance role is not in `instance_role_arns` | Add the instance role ARN |
| `HEALTH_CONSTRAINTS` failures | `ValidateService` health check fails | Check `/var/log/aws/codedeploy-agent/` and the app logs on the instance |
