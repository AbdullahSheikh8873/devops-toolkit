# AWS — API Gateway HTTP API (`networking/api-gateway`)

An API Gateway v2 **HTTP API** with a Lambda proxy integration, an auto-deployed `$default` stage with JSON access logs and throttling, optional CORS, optional IAM or JWT authorization and an optional custom domain with a Route 53 alias.

## What this creates

- **HTTP API** `<project>-<env>-<name>` with CORS from `cors` (off by default).
- **Lambda proxy integration** (`AWS_PROXY`, payload format 2.0, 30 s timeout) to `lambda_function_arn`, and the **Lambda permission** that lets this API invoke it.
- **Routes** from `routes` (`$default` catches everything), with `authorization_type` `NONE`, `AWS_IAM` or `JWT` (plus a **JWT authorizer** from `jwt_authorizer`, e.g. Cognito).
- **`$default` stage**, auto-deploy, **throttling** (50 req/s, burst 100) and **JSON access logs** to `/aws/apigateway/<name>/access` (14-day retention).
- Optional **custom domain** (`custom_domain_name` + a regional ACM certificate, TLS 1.2), API mapping, a **Route 53 alias record** when `zone_id` is set, and `disable_execute_api_endpoint` to force clients onto the custom domain.

## Architecture

```mermaid
flowchart LR
  client((Client)) -->|HTTPS| dom[Custom domain<br/>optional, TLS 1.2]
  client -->|HTTPS| api[HTTP API<br/>$default stage, throttling]
  dom --> api
  api -->|JWT / IAM, optional| auth{Authorization}
  auth --> int[Lambda proxy integration<br/>payload 2.0]
  int --> fn[Lambda function]
  api -->|access logs| cw[CloudWatch Logs]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with API Gateway, Lambda (add-permission), CloudWatch Logs (and Route 53 for the custom domain) permissions.
- Apply first: `terraform/aws/compute/lambda` in the **same region** (its sample handler already speaks payload format 2.0).
- Custom domain: a certificate from `terraform/aws/networking/acm` in the same region, and the zone ID from `terraform/aws/networking/route53`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `lambda_function_arn` | Lambda function that handles every route (proxy integration). From compute/lambda: terraform output -raw function_arn | `string` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `authorization_type` | Route authorization: NONE (public), AWS_IAM (SigV4-signed callers) or JWT (OIDC/OAuth tokens, configure jwt_authorizer). | `string` | `"NONE"` | no |
| `certificate_arn` | ACM certificate for custom_domain_name, in the same region as the API. From networking/acm: terraform output -raw certificate_arn | `string` | `null` | no |
| `cors` | CORS for browser clients on other origins. Null = no CORS headers. Avoid ["*"] origins with allow_credentials. | `object({ allow_origins = list(string) allow_methods = optional(list(string), ["GET", "POST", "PUT", "DELETE", "OPTIONS"]) allow_headers = optional(list(string), ["content-type", "authorization"]) expose_headers = optional(list(string), []) allow_credentials = optional(bool, false) max_age = optional(number, 300) })` | `null` | no |
| `custom_domain_name` | Custom domain for the API, e.g. api.example.com. Null = only the execute-api URL. | `string` | `null` | no |
| `disable_execute_api_endpoint` | Turn off the default https://&lt;id&gt;.execute-api.&lt;region&gt;.amazonaws.com URL so clients must use the custom domain. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `integration_timeout_milliseconds` | How long API Gateway waits for the function (HTTP API maximum is 30 seconds). | `number` | `30000` | no |
| `jwt_authorizer` | JWT authorizer settings when authorization_type = JWT, e.g. a Cognito user pool issuer (https://cognito-idp.&lt;region&gt;.amazonaws.com/&lt;pool-id&gt;) and app client IDs. | `object({ issuer = string audience = list(string) })` | `null` | no |
| `log_kms_key_arn` | Optional KMS key ARN for the access log group. The key policy must allow the logs.&lt;region&gt;.amazonaws.com service. | `string` | `null` | no |
| `log_retention_days` | CloudWatch Logs retention for access logs, in days. | `number` | `14` | no |
| `name` | API role, used in its name: &lt;project&gt;-&lt;env&gt;-&lt;name&gt;. | `string` | `"api"` | no |
| `payload_format_version` | Lambda event format: 2.0 (simpler, recommended for HTTP APIs) or 1.0 (REST API compatible). | `string` | `"2.0"` | no |
| `region` | AWS region of the API (same region as the Lambda function). | `string` | `"us-east-1"` | no |
| `routes` | Route keys sent to the Lambda function, e.g. ["GET /", "ANY /items/{proxy+}"]. "$default" catches every request. | `list(string)` | `["$default"]` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `throttling_burst_limit` | Maximum burst of concurrent requests for the stage. | `number` | `100` | no |
| `throttling_rate_limit` | Steady-state requests per second for the stage (protects the function and your bill). | `number` | `50` | no |
| `zone_id` | Route 53 hosted zone in which to create the alias record for custom_domain_name. Null = create the DNS record yourself. From networking/route53: terraform output -raw zone_id | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `access_log_group_name` | CloudWatch log group with the access logs. |
| `api_endpoint` | Default execute-api URL (unusable when disable_execute_api_endpoint = true). |
| `api_id` | HTTP API ID. |
| `custom_domain_target` | Regional target domain for a DNS record you create yourself (when zone_id is null). |
| `custom_domain_url` | https URL of the custom domain (null when not configured). |
| `execution_arn` | Execution ARN prefix, for Lambda permissions and IAM policies (execute-api:Invoke). |
| `stage_invoke_url` | Invoke URL of the $default stage. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/networking/api-gateway
cp terraform.tfvars.example terraform.tfvars   # set project, owner, lambda_function_arn
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get the inputs from the other folders:

```bash
cd ../../compute/lambda    && terraform output -raw function_arn
cd ../../networking/acm    && terraform output -raw certificate_arn   # optional, custom domain
cd ../route53              && terraform output -raw zone_id           # optional, alias record
```

Call the API and read the access logs:

```bash
curl -s "$(terraform output -raw api_endpoint)/hello?name=dev"
aws logs tail "$(terraform output -raw access_log_group_name)" --follow
```

With `authorization_type = "JWT"`, send `Authorization: Bearer <token>`; with `AWS_IAM`, sign requests with SigV4 (e.g. `awscurl --service execute-api`).

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| HTTP API requests | on | $1.00 per million (first 300M); 1M/month free for 12 months on new accounts |
| Access logs | on | $0.50 per GB ingested (~1 KB per request) |
| Custom domain | off | $0 (ACM certificate free; Route 53 zone billed in `networking/route53`) |
| Lambda invocations | — | Billed in `compute/lambda` |
| **Total (defaults, light use)** | | **≈ $0-1** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- The Lambda permission is removed with this folder; the function itself stays (it belongs to `compute/lambda`).
- Destroy this folder before `networking/acm` if it uses the certificate (a certificate in use cannot be deleted).

## Security notes

- Routes are public by default (`authorization_type = "NONE"`) so the demo works with `curl`. For anything real, use `JWT` (Cognito or any OIDC provider) or `AWS_IAM`.
- Stage throttling caps abuse and cost; also cap the function with `reserved_concurrent_executions` in `compute/lambda`.
- The Lambda permission is scoped to this API's execution ARN, not all of API Gateway.
- Custom domains use the `TLS_1_2` security policy; set `disable_execute_api_endpoint = true` so the default URL cannot bypass the domain.
- HTTP APIs do not support AWS WAF directly; put CloudFront + WAF in front, or use a REST API, if you need WAF.
- Keep CORS origins explicit; never combine `allow_credentials` with `*` (rejected by validation).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `{"message":"Internal Server Error"}` (500) | Function error or malformed response | `aws logs tail /aws/lambda/<function>`; with payload 2.0 return `statusCode`, `headers`, `body` |
| `{"message":"Service Unavailable"}` (503) after 30 s | Function slower than the integration timeout | Speed it up or lower the function `timeout`; HTTP APIs cap at 30 s |
| `{"message":"Forbidden"}` / `Unauthorized` | Route needs IAM/JWT auth, or the token issuer/audience does not match | Send a valid token / SigV4 signature; check `jwt_authorizer` |
| `{"message":"Not Found"}` | No route matches the method + path | Add the route key, or use `$default` |
| `BadRequestException: The certificate ... in a different region` | Certificate not in the API region | Create it in the same region with `networking/acm` |
| `ResourceConflictException: The statement id ... already exists` | A permission with the same statement ID exists on the function | Remove the stale statement (`aws lambda remove-permission`) or import it |
