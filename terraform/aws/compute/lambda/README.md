# AWS — Lambda function (`compute/lambda`)

A Python 3.12 Lambda function packaged from the local `src/` folder, with its own least-privilege execution role, a log group with retention, JSON logs, and optional VPC access, dead-letter target and Function URL.

## What this creates

- **Lambda function** `<project>-<env>-<name>` (Python 3.12, arm64, 128 MB, 10 s) from `src/` zipped by `archive_file` into `.build/` (gitignored). The code is redeployed only when its hash changes.
- **Sample handler** `src/handler.py`: returns a JSON greeting with request details; works for direct invokes, Function URLs and API Gateway HTTP APIs (payload 2.0).
- **CloudWatch log group** `/aws/lambda/<function>` created up front with `log_retention_days` (14), JSON log format.
- **Execution role** that can write only to its own log group (plus X-Ray / DLQ permissions when those are enabled, `AWSLambdaVPCAccessExecutionRole` in a VPC, and `additional_policy_arns`).
- **Environment variables** from `environment_variables` (encrypted at rest with the aws/lambda key or `kms_key_arn`).
- Optional: **VPC config** (`subnet_ids` + `security_group_ids`), **dead-letter target** (SQS/SNS), **X-Ray** (`tracing_mode = "Active"`), **reserved concurrency**, **Function URL** (IAM auth by default, optional CORS).

## Architecture

```mermaid
flowchart LR
  src[src/handler.py] -->|archive_file zip| fn[Lambda function<br/>python3.12 arm64]
  caller((Invoke / API Gateway)) --> fn
  url[Function URL<br/>optional] -.-> fn
  fn --> logs[CloudWatch Logs<br/>14-day retention]
  fn -. VPC optional .-> vpc[Private subnets<br/>RDS, ElastiCache]
  fn -. failed async .-> dlq[SQS / SNS DLQ<br/>optional]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with Lambda, IAM and CloudWatch Logs permissions.
- No other folder is required. For VPC access: `terraform/aws/foundation/vpc` (private subnets) and `foundation/security-groups`; a function in a VPC needs a NAT Gateway or VPC endpoints to call AWS APIs or the internet.
- Code with third-party packages: install them into the source folder first (`pip install -r requirements.txt -t src/`), built for the chosen `architecture`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `additional_policy_arns` | Extra managed policy ARNs for the execution role (what the code may call). | `list(string)` | `[]` | no |
| `architecture` | Instruction set: arm64 (Graviton, ~20% cheaper per GB-second) or x86_64. Native dependencies must be built for it. | `string` | `"arm64"` | no |
| `dead_letter_target_arn` | SQS queue or SNS topic ARN receiving events that failed all async retries. Null = none. The role gets send/publish permission on it. | `string` | `null` | no |
| `enable_function_url` | Create a Lambda Function URL (a free HTTPS endpoint, no API Gateway). | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `environment_variables` | Environment variables for the function. Never put secrets here: read them from Secrets Manager / SSM at runtime. | `map(string)` | `{ GREETING = "Hello from Lambda" LOG_LEVEL = "INFO" }` | no |
| `function_url_auth_type` | AWS_IAM (callers sign requests with SigV4) or NONE (public: anyone on the internet can invoke and run up your bill). | `string` | `"AWS_IAM"` | no |
| `function_url_cors` | CORS for the Function URL (browser calls from another origin). Null = no CORS headers. | `object({ allow_origins = list(string) allow_methods = optional(list(string), ["GET", "POST"]) allow_headers = optional(list(string), ["content-type"]) max_age = optional(number, 300) })` | `null` | no |
| `handler` | Entry point as &lt;file&gt;.&lt;function&gt;. | `string` | `"handler.lambda_handler"` | no |
| `kms_key_arn` | Optional customer-managed KMS key for environment variables. Null = the AWS-managed aws/lambda key. | `string` | `null` | no |
| `log_kms_key_arn` | Optional KMS key ARN for the log group. The key policy must allow the logs.&lt;region&gt;.amazonaws.com service. | `string` | `null` | no |
| `log_retention_days` | CloudWatch Logs retention for the function log group, in days. | `number` | `14` | no |
| `memory_size` | Memory in MB (CPU scales with it). | `number` | `128` | no |
| `name` | Function role, used in its name: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"hello"` | no |
| `region` | AWS region to deploy the function into. | `string` | `"us-east-1"` | no |
| `reserved_concurrent_executions` | Concurrency reserved for (and capping) this function. -1 = unreserved, 0 = throttle every invocation. | `number` | `-1` | no |
| `runtime` | Lambda runtime. | `string` | `"python3.12"` | no |
| `security_group_ids` | Security groups for the function ENIs (required with subnet_ids). From foundation/security-groups: terraform output -raw app_security_group_id | `list(string)` | `[]` | no |
| `source_dir` | Folder with the function code, zipped on every plan. Null = the sample in ./src. | `string` | `null` | no |
| `subnet_ids` | Private subnets to run the function in (to reach RDS, ElastiCache ...). Empty = no VPC. From foundation/vpc: terraform output -json private_subnet_ids | `list(string)` | `[]` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `timeout` | Timeout in seconds. Keep it below 30 behind API Gateway (its integration limit). | `number` | `10` | no |
| `tracing_mode` | X-Ray tracing: PassThrough (off unless the caller traces) or Active. | `string` | `"PassThrough"` | no |

## Outputs

| Name | Description |
|------|-------------|
| `function_arn` | Lambda function ARN. Input lambda_function_arn for networking/api-gateway. |
| `function_name` | Lambda function name. |
| `function_url` | Function URL (null when enable_function_url = false). |
| `invoke_arn` | ARN used by API Gateway integrations. |
| `log_group_name` | CloudWatch log group of the function. |
| `role_arn` | Execution role ARN. |
| `role_name` | Execution role name: attach more policies to it for what the code calls. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/compute/lambda
cp terraform.tfvars.example terraform.tfvars   # set project and owner
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Invoke it and read the logs:

```bash
aws lambda invoke --function-name "$(terraform output -raw function_name)" \
  --cli-binary-format raw-in-base64-out --payload '{}' /dev/stdout
aws logs tail "$(terraform output -raw log_group_name)" --follow
```

Function URL with IAM auth (`enable_function_url = true`): sign the request, e.g. with [awscurl](https://github.com/okigan/awscurl):

```bash
awscurl --service lambda --region us-east-1 "$(terraform output -raw function_url)"
```

Pass the function to API Gateway:

```bash
terraform output -raw function_arn   # -> networking/api-gateway: lambda_function_arn
```

Optional VPC inputs from other folders:

```bash
cd ../../foundation/vpc && terraform output -json private_subnet_ids
cd ../security-groups   && terraform output -raw app_security_group_id
```

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Requests | on | $0.20 per million (1M/month free tier, always) |
| Compute, arm64 | on | $0.0000133 per GB-s (400,000 GB-s/month free tier). 1M requests x 100 ms x 128 MB ≈ $0.17 |
| CloudWatch Logs | on | $0.50 per GB ingested |
| Function URL | off | $0 (only the invocations) |
| X-Ray (`tracing_mode = "Active"`) | off | 100,000 traces/month free, then $5 per million |
| VPC access | off | $0 for Lambda; a NAT Gateway for outbound access is ~$33 in `foundation/vpc` |
| **Total (defaults, light use)** | | **≈ $0** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Functions in a VPC leave Hyperplane ENIs that AWS removes up to ~20 minutes after the function is deleted; destroying the subnets or security groups before that fails with `DependencyViolation`. Wait and retry.
- The log group and its logs are deleted. The local zip in `.build/` stays (gitignored).

## Security notes

- The execution role can write only to its own log group; add what the code needs through `additional_policy_arns` with least-privilege policies.
- The role trust policy is limited to this account (`aws:SourceAccount`).
- `function_url_auth_type = "NONE"` makes the function public: anyone can invoke it and drive cost. Prefer `AWS_IAM`, or put API Gateway / CloudFront + WAF in front, and cap it with `reserved_concurrent_executions`.
- Never store secrets in `environment_variables`; read them from Secrets Manager or SSM Parameter Store at runtime (`security/secrets-manager`, `security/ssm-parameter-store`).
- For production: `kms_key_arn` and `log_kms_key_arn` with customer-managed keys, `tracing_mode = "Active"`, a dead-letter target for async invocations, and longer log retention.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `Runtime.ImportModuleError: No module named ...` | Dependency not in the zip, or `handler` does not match the file/function name | `pip install -t <source_dir>`; keep `handler = "<file>.<function>"` |
| `Runtime.InvalidEntrypoint` / `exec format error` | Native package built for the wrong architecture | Build for `arm64` (`--platform manylinux2014_aarch64`) or set `architecture = "x86_64"` |
| `403 Forbidden` from a public Function URL | Missing invoke permissions | Keep both `aws_lambda_permission` resources (created automatically when `function_url_auth_type = "NONE"`) |
| `Task timed out after 10.00 seconds` in a VPC | No route to the internet / AWS API from the private subnets | NAT Gateway or VPC endpoints in `foundation/vpc`; raise `timeout` |
| `InvalidParameterValueException: The provided execution role does not have permissions to call CreateNetworkInterface` | Role changed before the VPC policy attached | Apply again; the attachment is a dependency of the function |
| `ResourceAlreadyExistsException: The specified log group already exists` | Lambda created `/aws/lambda/<name>` before Terraform (earlier manual run) | `terraform import aws_cloudwatch_log_group.this /aws/lambda/<name>` |
