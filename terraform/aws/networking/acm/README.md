# AWS — ACM certificate (`networking/acm`)

A public TLS certificate from AWS Certificate Manager, validated through DNS records in a Route 53 hosted zone. ACM renews it automatically as long as the validation records stay in place.

> **CloudFront certificates must be created in `us-east-1`**, whatever region the rest of the stack uses. ALB, NLB and regional API Gateway certificates must be in the same region as that resource.

## What this creates

- **ACM certificate** for `domain_name` plus `subject_alternative_names` (wildcards allowed), DNS validation, `RSA_2048` key (or ECDSA), certificate transparency logging on, `create_before_destroy` so a replacement never leaves listeners without a certificate.
- **Route 53 validation CNAMEs** in `zone_id`, one per name (an apex and its wildcard share one).
- **Validation wait** (`aws_acm_certificate_validation`): the apply finishes only when the certificate is `ISSUED`, so the ARN output is ready to use (`wait_for_validation`).

## Architecture

```mermaid
flowchart LR
  tf[terraform apply] --> cert[ACM certificate<br/>PENDING_VALIDATION]
  cert -->|validation CNAMEs| zone[Route 53 zone]
  acm[ACM] -->|DNS lookup| zone
  acm --> issued[Certificate ISSUED<br/>auto-renews]
  issued --> alb[ALB / NLB / API Gateway<br/>same region]
  issued --> cf[CloudFront<br/>us-east-1 only]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with ACM and Route 53 permissions.
- A public hosted zone that is **already delegated** (resolvable from the internet): apply `terraform/aws/networking/route53` and set its name servers at the registrar first. ACM cannot validate through a zone nobody can resolve.
- All names must be in that zone or its subdomains.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `domain_name` | Primary domain of the certificate, e.g. example.com or *.example.com. | `string` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `zone_id` | Route 53 public hosted zone that receives the DNS validation records. From networking/route53: terraform output -raw zone_id | `string` | n/a | yes |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `key_algorithm` | Key algorithm. RSA_2048 works everywhere; EC_prime256v1 is faster and supported by ALB, NLB, CloudFront and API Gateway. | `string` | `"RSA_2048"` | no |
| `region` | Region of the certificate: the region of the ALB/NLB/API Gateway that uses it. Certificates for CloudFront must be in us-east-1. | `string` | `"us-east-1"` | no |
| `subject_alternative_names` | Additional names on the certificate, e.g. ["www.example.com", "*.example.com"]. All must be in zone_id (or its subdomains). | `list(string)` | `[]` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |
| `wait_for_validation` | Make apply wait until the certificate is ISSUED, so folders using it can be applied right after. | `bool` | `true` | no |

## Outputs

| Name | Description |
|------|-------------|
| `certificate_arn` | Certificate ARN (validated when wait_for_validation = true). Input certificate_arn for networking/alb, nlb, cloudfront (us-east-1 only) and api-gateway. |
| `domain_name` | Primary domain of the certificate. |
| `region` | Region of the certificate (must match the region of the resource that uses it; us-east-1 for CloudFront). |
| `status` | Certificate status at the end of the apply (ISSUED, PENDING_VALIDATION ...). |
| `subject_alternative_names` | All names covered by the certificate. |
| `validation_record_fqdns` | DNS validation records created in the hosted zone (keep them: ACM uses them for automatic renewal). |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/networking/acm
cp terraform.tfvars.example terraform.tfvars   # set project, owner, domain_name, zone_id (and region)
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan                          # usually 2-10 minutes until ISSUED
```

Get the zone ID from the route53 folder:

```bash
cd ../route53 && terraform output -raw zone_id
```

Use the certificate:

```bash
terraform output -raw certificate_arn   # -> networking/alb, nlb, api-gateway (same region) or cloudfront (us-east-1)
aws acm describe-certificate --certificate-arn "$(terraform output -raw certificate_arn)" --query 'Certificate.Status'
```

Need certificates in two regions (e.g. an ALB in eu-west-1 and CloudFront)? Use two copies of this folder with different `region` values and state keys.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Public ACM certificate used with integrated services (ALB, CloudFront, API Gateway) | on | **$0** |
| Validation records in Route 53 | on | $0 (queries negligible) |
| **Total (defaults)** | | **$0** |

Exportable public certificates and private CA certificates are billed, but this folder creates neither. Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- Destroy the folders that use the certificate first (ALB/NLB listeners, CloudFront, API Gateway domains): a certificate in use cannot be deleted (`ResourceInUseException`).
- The validation CNAMEs are removed from the zone with this folder.

## Security notes

- The private key never leaves ACM; nothing secret is stored in state.
- Certificate transparency logging stays on, so mis-issued certificates for your domain are publicly detectable.
- Keep the validation CNAMEs: they are how ACM proves control at renewal time.
- Add a CAA record in the zone allowing `amazon.com` to issue, to block other CAs.
- Prefer exact names over wildcards in production when the set of hostnames is known.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Apply waits until `timeout while waiting for state to become 'ISSUED'` | The zone is not delegated, so ACM cannot see the CNAMEs | Set the zone's name servers at the registrar; check with `dig +short CNAME <validation record>` |
| `Invalid for_each argument ... known only after apply` | Validation records keyed by an unknown value (custom edits) | Keep the `domain_name`-keyed map in `main.tf` |
| `CertificateNotFound` when an ALB / CloudFront uses the ARN | Certificate in another region | Create it in the resource region; `us-east-1` for CloudFront |
| `ResourceInUseException` on destroy | A listener / distribution still uses the certificate | Destroy or update those folders first |
| `LimitExceededException` | Too many certificates requested in the last year | Reuse certificates or request a quota increase |
| `CAA_ERROR` / `FAILED` status | A CAA record forbids Amazon | Add `0 issue "amazon.com"` to the CAA record |
