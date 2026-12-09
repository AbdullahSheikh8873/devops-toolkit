# AWS — Route 53 public DNS (`networking/route53`)

A public hosted zone (created here, or an existing one you name) with alias records to AWS endpoints such as an ALB or CloudFront, standard records (CNAME, TXT, MX ...) from a map, and optional endpoint health checks.

## What this creates

- **Public hosted zone** for `domain_name` (`create_zone = true`), or a lookup of the existing public zone with that exact name (`create_zone = false`, e.g. the zone Route 53 made when you registered the domain).
- **Alias records** from `alias_records` (A/AAAA): ALB/NLB (`alb_dns_name` + `alb_zone_id` from `networking/alb`), CloudFront (zone ID `Z2FDTNDATAQYW2`), API Gateway custom domains. Alias queries to AWS resources are free.
- **Standard records** from `records`: the example has a `www` CNAME and an SPF TXT record saying the domain sends no mail.
- **Health checks** from `health_checks` (HTTP/HTTPS/TCP, SNI on for HTTPS), for failover routing or CloudWatch alarms.

## Architecture

```mermaid
flowchart LR
  reg[Domain registrar] -->|NS records| zone[Route 53 public zone<br/>example.com]
  zone -->|A alias apex| alb[ALB]
  zone -->|A alias cdn| cf[CloudFront]
  zone -->|CNAME www| apex[example.com]
  hc[Health check<br/>optional] -.->|HTTPS /healthz| alb
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with Route 53 permissions.
- A domain you control. If it is registered elsewhere (or this is a subdomain of a zone elsewhere), you must set the `name_servers` output as NS records at the registrar / parent zone after the first apply.
- For alias records: the target folder applied first, e.g. `terraform/aws/networking/alb` or `networking/cloudfront`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `domain_name` | Domain of the public hosted zone, e.g. example.com or dev.example.com (no trailing dot). | `string` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `alias_records` | Alias records to AWS endpoints. name is relative to the zone ("" = apex, "www" = www.&lt;domain&gt;). ALB: dns_name/zone_id = alb_dns_name/alb_zone_id outputs of networking/alb. CloudFront: its domain name and zone ID Z2FDTNDATAQYW2. | `map(object({ name = string type = optional(string, "A") dns_name = string zone_id = string evaluate_target_health = optional(bool, true) }))` | `{}` | no |
| `create_zone` | Create the public hosted zone. False = use the existing public zone named domain_name (e.g. the one Route 53 created when you registered the domain). | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `force_destroy` | Let terraform destroy delete the zone even if it holds records created outside this folder (e.g. ACM validation records). Only applies to a zone this folder created. | `bool` | `false` | no |
| `health_checks` | Endpoint health checks (~$0.50-0.75/month each). Use their IDs for failover routing or CloudWatch alarms. | `map(object({ fqdn = string type = optional(string, "HTTPS") port = optional(number) resource_path = optional(string, "/") failure_threshold = optional(number, 3) request_interval = optional(number, 30) }))` | `{}` | no |
| `records` | Standard records (CNAME, TXT, MX, A ...). name is relative to the zone ("" = apex). TXT values longer than 255 chars must be split into quoted chunks. | `map(object({ name = string type = string ttl = optional(number, 300) records = list(string) }))` | `{}` | no |
| `region` | AWS region of the provider. Route 53 is global; this only sets the API endpoint region. | `string` | `"us-east-1"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `alias_record_fqdns` | FQDNs of the alias records, keyed like alias_records. |
| `health_check_ids` | Health check IDs, keyed like health_checks. |
| `name_servers` | Name servers of the zone created here: set them at your registrar (empty when create_zone = false). |
| `record_fqdns` | FQDNs of the standard records, keyed like records. |
| `zone_id` | Hosted zone ID. Input zone_id for networking/acm (DNS validation) and networking/api-gateway. |
| `zone_name` | Domain of the hosted zone. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/networking/route53
cp terraform.tfvars.example terraform.tfvars   # set project, owner, domain_name, records
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Get alias targets from the other folders:

```bash
cd ../alb && terraform output -raw alb_dns_name && terraform output -raw alb_zone_id
cd ../cloudfront && terraform output -raw distribution_domain_name     # zone ID is always Z2FDTNDATAQYW2
```

Delegate the zone (new zone only) and check resolution:

```bash
terraform output -json name_servers    # set these 4 NS records at your registrar / parent zone
dig +short NS dev.example.com
dig +short dev.example.com
```

The zone ID feeds certificate validation:

```bash
terraform output -raw zone_id   # -> networking/acm zone_id, networking/api-gateway zone_id
```

Typical order for a site with HTTPS: `route53` (zone only) → `acm` → `alb` / `cloudfront` → `route53` again with the alias records.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| Hosted zone | on | $0.50 (first 25 zones) |
| Standard queries | on | $0.40 per million; alias queries to AWS resources are free |
| Health check, AWS endpoint | off | $0.50 each (+$1-2 for HTTPS/string match/fast interval options) |
| Health check, non-AWS endpoint | off | $0.75 each |
| Domain registration | — | Billed separately per year by the registrar |
| **Total (defaults)** | | **≈ $0.50** |

Prices are estimates; Route 53 is a global service. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- A zone that still holds records created elsewhere (e.g. ACM validation CNAMEs from `networking/acm`) cannot be deleted: destroy those folders first, or set `force_destroy = true`.
- An existing zone (`create_zone = false`) is never deleted; only the records this folder created are removed.
- Remove the NS delegation at the registrar / parent zone after deleting a zone, so the name does not point at deleted name servers.

## Security notes

- Records only point at endpoints you choose; nothing in the zone is secret, but keep it minimal (no internal hostnames in public DNS).
- Add a CAA record (e.g. `0 issue "amazon.com"`) so only ACM can issue certificates for the domain.
- The default SPF record `v=spf1 -all` stops others from spoofing mail from a domain that sends none; replace it if the domain sends email.
- DNSSEC and query logging are not enabled here (both need extra us-east-1 resources and registrar steps); enable them for production domains.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `no matching Route 53 Hosted Zone found` | `create_zone = false` but no public zone with exactly that name exists | Check `aws route53 list-hosted-zones`, or set `create_zone = true` |
| `HostedZoneNotEmpty` on destroy | Records created outside this folder remain | Destroy `networking/acm` etc. first, or `force_destroy = true` |
| `RRSet of type CNAME with DNS name ... is not permitted at apex` | CNAME at the zone apex | Use an alias record for the apex |
| `Tried to create resource record set ... but it already exists` | Record exists (manual, or another folder) | Import it (`terraform import 'aws_route53_record.this["www"]' <zone>_www.<domain>_CNAME`) or delete it |
| Names do not resolve after apply | Registrar still points at old name servers | Set the `name_servers` output at the registrar; propagation can take up to 48 h |
| `InvalidChangeBatch ... Tried to create an alias that targets ..., but it doesn't exist` | Wrong `dns_name` / `zone_id` pair | Use the `alb_dns_name` and `alb_zone_id` outputs of the same ALB |
