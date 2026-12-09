# AWS — CloudFront + private S3 (`networking/cloudfront`)

A CloudFront distribution in front of a private S3 bucket using **Origin Access Control** (OAC, not the legacy OAI), with HTTPS-only viewers, a security headers policy, the AWS managed caching policy, optional custom domain + ACM certificate, optional WAF and a sample page so it works right after apply.

## What this creates

- **Private S3 bucket** `<project>-<env>-site-<suffix>`: all public access blocked, object ownership enforced, versioning (old versions expire after 30 days), SSE-S3 (or SSE-KMS with `kms_key_arn`), bucket policy that allows **only this distribution** (`AWS:SourceArn`) to read and denies non-TLS access.
- **Origin Access Control** signing every origin request with SigV4.
- **Distribution**: `PriceClass_100`, HTTP/2 and HTTP/3, IPv6, `redirect-to-https`, compression, `Managed-CachingOptimized` cache policy, `index.html` as root object, optional SPA mode (403/404 → `/index.html`), optional geo restriction.
- **Response headers policy**: HSTS (2 years, includeSubDomains; preload opt-in), `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: strict-origin-when-cross-origin`, `X-XSS-Protection` and a strict default **Content-Security-Policy**.
- Optional **custom domain** (`aliases` + an ACM certificate from **us-east-1**, TLS 1.2+ with SNI) and optional **WAF** web ACL (`web_acl_arn`).
- **Sample page** `site/index.html` uploaded to the bucket (`upload_sample_index`).

## Architecture

```mermaid
flowchart LR
  user((Browser)) -->|HTTPS, HTTP redirects| cf[CloudFront<br/>security headers, cache]
  waf[WAF web ACL<br/>optional] -.-> cf
  cf -->|OAC SigV4| s3[(Private S3 bucket<br/>versioned, encrypted)]
  dns[Route 53 alias<br/>optional] -.-> cf
  acm[ACM cert us-east-1<br/>optional] -.-> cf
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with CloudFront and S3 permissions.
- No other folder is required for the default `*.cloudfront.net` domain.
- Custom domain: a certificate from `terraform/aws/networking/acm` applied with **`region = "us-east-1"`** covering every alias, then an alias record in `terraform/aws/networking/route53`.
- WAF: a web ACL with scope `CLOUDFRONT` (created in us-east-1) from `security/waf` (Phase 4).

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `acm_certificate_arn` | ACM certificate in us-east-1 for the aliases. From networking/acm (region = us-east-1): terraform output -raw certificate_arn | `string` | `null` | no |
| `aliases` | Custom domain names (CNAMEs) such as ["www.example.com"]. Requires acm_certificate_arn covering them. | `list(string)` | `[]` | no |
| `bucket_name` | Name of the private origin bucket. Null = &lt;project&gt;-&lt;env&gt;-site-&lt;random suffix&gt;. | `string` | `null` | no |
| `content_security_policy` | Content-Security-Policy header sent with every response. Null = no CSP header. Loosen it if your site loads scripts or fonts from other origins. | `string` | `"default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; object-src 'none'; frame-ancestors 'none'; base-uri 'self'"` | no |
| `default_root_object` | Object returned for requests to /. | `string` | `"index.html"` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `force_destroy` | Let terraform destroy delete the bucket with all objects and versions. Set false in production. | `bool` | `true` | no |
| `geo_restriction` | Country restriction: type none, whitelist or blacklist with ISO 3166-1 alpha-2 codes. | `object({ type = optional(string, "none") locations = optional(list(string), []) })` | `{}` | no |
| `hsts_preload` | Add the preload directive to HSTS. Only for a domain (and all its subdomains) that will be HTTPS-only for good: once submitted to hstspreload.org, removal takes months. | `bool` | `false` | no |
| `kms_key_arn` | Optional customer-managed KMS key for the bucket (SSE-KMS). Null = SSE-S3. The key policy must let cloudfront.amazonaws.com decrypt for this distribution. | `string` | `null` | no |
| `minimum_protocol_version` | Minimum TLS version for viewers when a custom certificate is used. | `string` | `"TLSv1.2_2021"` | no |
| `noncurrent_version_expiration_days` | Days to keep overwritten/deleted object versions (rollback window for site deploys). | `number` | `30` | no |
| `price_class` | Edge locations used: PriceClass_100 (North America, Europe; cheapest), PriceClass_200, PriceClass_All. | `string` | `"PriceClass_100"` | no |
| `region` | AWS region of the origin S3 bucket. CloudFront itself is global. | `string` | `"us-east-1"` | no |
| `spa_mode` | Single-page app: return /index.html with status 200 for 403/404 so client-side routes work. | `bool` | `false` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `upload_sample_index` | Upload site/index.html so the distribution serves a page right away. Turn off once you deploy your own content (aws s3 sync). | `bool` | `true` | no |
| `web_acl_arn` | WAFv2 web ACL ARN with scope CLOUDFRONT (created in us-east-1), e.g. from security/waf. Null = no WAF. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `bucket_arn` | Origin bucket ARN. |
| `bucket_name` | Private origin bucket: upload the site here. |
| `deploy_commands` | Upload a local ./dist folder and invalidate the cache. |
| `distribution_arn` | CloudFront distribution ARN. |
| `distribution_domain_name` | *.cloudfront.net domain name. Alias target for networking/route53 (zone ID Z2FDTNDATAQYW2). |
| `distribution_hosted_zone_id` | Route 53 hosted zone ID for alias records to the distribution. |
| `distribution_id` | CloudFront distribution ID (for cache invalidations). |
| `url` | HTTPS URL of the site (first alias if set, otherwise the cloudfront.net domain). |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/networking/cloudfront
cp terraform.tfvars.example terraform.tfvars   # set project and owner
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan                          # the distribution takes ~5 minutes to deploy
curl -sI "$(terraform output -raw url)"         # 200 plus the security headers
```

Custom domain inputs from the other folders:

```bash
cd ../acm && terraform output -raw certificate_arn       # must be an arn:aws:acm:us-east-1:... ARN
cd ../route53                                            # then add an alias record:
#   cdn = { name = "www", dns_name = "<distribution_domain_name>", zone_id = "Z2FDTNDATAQYW2", evaluate_target_health = false }
```

Deploy your own site:

```bash
aws s3 sync ./dist "s3://$(terraform output -raw bucket_name)" --delete
aws cloudfront create-invalidation --distribution-id "$(terraform output -raw distribution_id)" --paths '/*'
```

Set `upload_sample_index = false` once you deploy your own content, so Terraform does not overwrite `index.html`.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| CloudFront data transfer out | on | First 1 TB/month free, then from $0.085/GB (PriceClass_100) |
| CloudFront requests | on | First 10M/month free, then $0.0100 per 10,000 HTTPS requests |
| S3 storage | on | $0.023 per GB-month (a small site: cents) |
| Cache invalidations | on demand | First 1,000 paths/month free, then $0.005 per path |
| WAF web ACL | off | $5 + $1 per rule + $0.60 per million requests |
| Custom domain certificate (ACM) | off | $0 |
| **Total (defaults, small site)** | | **≈ $0-1** |

Prices are estimates (pay-as-you-go). Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy   # disabling and deleting a distribution takes ~5-15 minutes
```

- With `force_destroy = false`, empty the bucket including all versions first (S3 console *Empty*), otherwise the bucket delete fails.
- Destroy the Route 53 alias records pointing at the distribution before or together with it.

## Security notes

- The bucket is private: no public access, no website endpoint; only this distribution can read it (OAC + `AWS:SourceArn` condition). Direct S3 URLs return 403.
- Viewers are redirected to HTTPS; custom domains use TLS 1.2+ (`minimum_protocol_version`).
- The CSP default only allows same-origin scripts, styles (inline allowed), images and fonts. Loosen `content_security_policy` deliberately if your site uses CDNs or analytics.
- `hsts_preload = true` adds the preload directive; only use it for a domain that will stay HTTPS-only with all subdomains.
- For production: attach a WAF web ACL (`web_acl_arn`), enable CloudFront standard logging, `force_destroy = false`, and consider `kms_key_arn` (the key policy must allow `cloudfront.amazonaws.com` to decrypt with an `AWS:SourceArn` condition for this distribution).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `InvalidViewerCertificate` | Certificate not in us-east-1, not ISSUED, or does not cover every alias | Create it with `networking/acm` and `region = "us-east-1"`, including all aliases |
| `CNAMEAlreadyExists` | The alias is used by another distribution (any account) | Remove it from the other distribution, or use another hostname |
| `403 AccessDenied` from the site | Object missing (and no ListBucket), or wrong `AWS:SourceArn` after recreating the distribution | Upload the object; re-apply so the bucket policy has the current distribution ARN |
| Old content after a deploy | Cached at the edge | `aws cloudfront create-invalidation --paths '/*'`, or use versioned file names |
| Deep links return 403/404 in a single-page app | No error mapping for client-side routes | `spa_mode = true` |
| Browser console shows CSP violations | Default CSP blocks third-party scripts/styles | Adjust `content_security_policy` (or set it to null) |
