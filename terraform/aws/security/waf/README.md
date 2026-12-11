# AWS — WAFv2 web ACL (`security/waf`)

A WAFv2 web ACL for regional resources (ALB, API Gateway REST API, ...) or CloudFront, with the core AWS managed rule groups, a per-IP rate limit, an optional IP block list, logging to CloudWatch Logs and associations to the resources it protects.

## What this creates

- **Web ACL** `<project>-<env>-web-acl`, scope `REGIONAL` (default) or `CLOUDFRONT`, default action allow. Rules in evaluation order:
  - priority 0 **blocked-ips** (only when `blocked_ip_cidrs` is set) — IP set, block;
  - priority 1 **rate-limit** — 2,000 requests per IP per 5 minutes, block (or count);
  - priority 10 **AWSManagedRulesAmazonIpReputationList** — known bots and malicious IPs;
  - priority 20 **AWSManagedRulesCommonRuleSet** — OWASP Top 10 style protections;
  - priority 30 **AWSManagedRulesKnownBadInputsRuleSet** — Log4j, exploit payloads;
  - priority 40 **AWSManagedRulesSQLiRuleSet** — SQL injection.
- **Logging** to the log group `aws-waf-logs-<project>-<env>` (14 days), only blocked and counted requests by default, with the `authorization` and `cookie` headers redacted, plus the log resource policy for the delivery service.
- **Associations** with every ARN in `associated_resource_arns` (REGIONAL only). For CloudFront, pass `web_acl_arn` to `networking/cloudfront`.

## Architecture

```mermaid
flowchart LR
  client[Clients] --> acl{Web ACL}
  acl -->|0 IP block list| block[403]
  acl -->|1 rate limit| block
  acl -->|10-40 managed rules| block
  acl -->|allowed| res[ALB / REST API stage<br/>or CloudFront]
  acl -. blocked + counted .-> logs[(CloudWatch Logs<br/>aws-waf-logs-*)]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with `wafv2:*`, `logs:*` (log group, resource policy) permissions.
- A resource to protect, applied first:
  - ALB from `terraform/aws/networking/alb` (`alb_arn`), in the same region;
  - CloudFront from `terraform/aws/networking/cloudfront`: create this ACL with `scope = "CLOUDFRONT"` in `us-east-1`, then set `web_acl_arn` there.
- **HTTP APIs (API Gateway v2, `terraform/aws/networking/api-gateway`) cannot be associated with WAF.** Put CloudFront in front of them, or use a REST API.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `associated_resource_arns` | REGIONAL only: ARNs to protect: ALBs (networking/alb alb_arn), API Gateway REST API stages, AppSync APIs, Cognito user pools. HTTP APIs (API Gateway v2, networking/api-gateway) cannot be associated with WAF. For CloudFront pass web_acl_arn to networking/cloudfront instead. | `list(string)` | `[]` | no |
| `blocked_ip_cidrs` | IPv4 CIDRs blocked before every other rule, e.g. ["203.0.113.0/24"]. Empty = no IP set. | `list(string)` | `[]` | no |
| `enable_logging` | Send WAF logs to the CloudWatch log group aws-waf-logs-&lt;project&gt;-&lt;env&gt;. | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `log_kms_key_arn` | KMS key ARN for the log group. Its policy must allow logs.&lt;region&gt;.amazonaws.com (security/kms service_principals). Null = AWS-owned key. | `string` | `null` | no |
| `log_only_blocked_and_counted` | Keep only BLOCK and COUNT requests in the logs (much cheaper on busy sites). false = log every request. | `bool` | `true` | no |
| `log_retention_days` | Log retention in days. | `number` | `14` | no |
| `managed_rule_groups` | Managed rule groups by rule name. count_only = true only counts matches (use it for a first rollout); rules_to_count switches single rules of a group to count. Priorities must be unique and above 1 (0 = IP block list, 1 = rate limit). | `map(object({ name = string priority = number vendor_name = optional(string, "AWS") version = optional(string) count_only = optional(bool, false) rules_to_count = optional(list(string), []) }))` | `{ "aws-ip-reputation" = { name = "AWSManagedRulesAmazonIpReputationList" priority = 10 } "aws-common" = { name = "AWSManagedRulesCommonRuleSet" priority = 20 } "aws-known-bad-inputs" = { name = "AWSManagedRulesKnownBadInputsRuleSet" priority = 30 } "aws-sqli" = { name = "AWSManagedRulesSQLiRuleSet" priority = 40 } }` | no |
| `rate_limit` | Maximum requests per client IP within rate_limit_window_sec before the rate rule acts. | `number` | `2000` | no |
| `rate_limit_action` | What the rate rule does: block, or count (observe only). | `string` | `"block"` | no |
| `rate_limit_window_sec` | Rate evaluation window in seconds: 60, 120, 300 or 600. | `number` | `300` | no |
| `region` | AWS region. REGIONAL ACLs must be in the region of the protected resource; CLOUDFRONT ACLs must be in us-east-1. | `string` | `"us-east-1"` | no |
| `scope` | REGIONAL (ALB, API Gateway REST API, AppSync, Cognito) or CLOUDFRONT (needs region = us-east-1). | `string` | `"REGIONAL"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `associated_resource_arns` | Resources this ACL is associated with. |
| `blocked_ip_set_arn` | ARN of the blocked IP set (null when blocked_ip_cidrs is empty). |
| `log_group_name` | CloudWatch log group with WAF logs (null when logging is off). |
| `web_acl_arn` | Web ACL ARN. For CLOUDFRONT scope: input web_acl_arn of networking/cloudfront. |
| `web_acl_capacity` | Web ACL capacity units (WCU) in use; 1,500 are included in the base price. |
| `web_acl_id` | Web ACL ID. |
| `web_acl_name` | Web ACL name. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/security/waf
cp terraform.tfvars.example terraform.tfvars   # set project, owner, scope, associated_resource_arns
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Dependency inputs:

```bash
cd ../../networking/alb && terraform output -raw alb_arn   # -> associated_resource_arns (REGIONAL)
# CloudFront: apply here with scope = "CLOUDFRONT", then
terraform output -raw web_acl_arn                          # -> web_acl_arn in networking/cloudfront
```

Check that it works (expect HTTP 403 for an SQL injection probe):

```bash
curl -s -o /dev/null -w '%{http_code}\n' "http://<alb-dns>/?id=1%27%20OR%20%271%27=%271"
aws logs tail "$(terraform output -raw log_group_name)" --since 10m
```

First rollout on a live site: set `count_only = true` on each managed group and `rate_limit_action = "count"`, watch the logs for false positives, then switch to blocking.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Web ACL | on | $5.00 |
| Rules (rate limit + 4 managed groups) | on | $5.00 ($1 each; AWS managed groups have no extra subscription fee) |
| Requests | on | $0.60 per million |
| IP set rule (`blocked_ip_cidrs`) | off | +$1.00 |
| Logs (blocked/counted only) | on | $0.50 per GB ingested; usually cents |
| Logging every request (`log_only_blocked_and_counted = false`) | off | Can reach dollars per million requests |
| Bot Control / Fraud Control groups | off | $10+/month plus per-request fees |
| **Total (defaults, light traffic)** | | **≈ $10–11** |

Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Associations are removed first, then the ACL. If `networking/cloudfront` still references the ACL, remove `web_acl_arn` there and apply before destroying this folder.
- The log group and its logs are deleted with the folder.

## Security notes

- Managed rule groups block by default; the rate rule protects against simple floods and credential stuffing per IP.
- Logs keep only blocked and counted requests and never contain `Authorization` headers or cookies.
- The log delivery policy only accepts deliveries for this account (`aws:SourceAccount`, `aws:SourceArn`).
- For production: tune exclusions with `rules_to_count` instead of disabling whole groups, add `AWSManagedRulesBotControlRuleSet` or account takeover protection where the budget allows, alarm on the `BlockedRequests` metric (`monitoring/cloudwatch`), and consider Shield Advanced for DDoS-sensitive workloads.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `WAFInvalidParameterException ... resource ARN` on association | Resource in another region, or an HTTP API (v2) | Deploy the ACL in the resource's region; HTTP APIs are not supported |
| `WAFNonexistentItemException` / scope error for CloudFront | ACL created with `REGIONAL` scope or outside us-east-1 | `scope = "CLOUDFRONT"` and `region = "us-east-1"` |
| `WAFLimitsExceededException: ... capacity` | Too many or too large rule groups (1,500 WCU included, 5,000 max) | Remove groups or request a higher limit; check `web_acl_capacity` |
| Legitimate requests blocked (e.g. uploads) | `SizeRestrictions_BODY` or another common rule | Add the rule name to `rules_to_count` for that group |
| `WAFLogDestinationPermissionIssueException` | Log resource policy missing or log group name without `aws-waf-logs-` | Keep the generated name; apply again so the resource policy exists first |
