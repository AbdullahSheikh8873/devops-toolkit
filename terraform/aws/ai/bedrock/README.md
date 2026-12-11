# AWS — Amazon Bedrock (`ai/bedrock`)

Least-privilege access to Amazon Bedrock models, a **guardrail** (content filters, denied topics, PII masking, profanity) with a published version, **model invocation logging** to S3 and CloudWatch Logs, and a sample Python script (`scripts/invoke.py`) that calls a model through the guardrail.

## What this creates

- **Invoke policy** `<project>-<env>-bedrock-invoke`: `bedrock:InvokeModel` and `InvokeModelWithResponseStream` on the models in `model_ids` only, `bedrock:ApplyGuardrail` on this guardrail. Inference profile IDs (`us.`, `eu.`, `apac.`, `global.`, ...) get the profile ARN plus the foundation model ARNs the profile routes to.
- **Invoke role** (same name, `create_role`) trusted by `role_trusted_services` (default Lambda, scoped with `aws:SourceAccount`) and/or `role_trusted_principal_arns`. With `enforce_guardrail = true` the policy denies model calls that do not pass this guardrail version.
- **Guardrail** `<project>-<env>-guardrail` with working examples you can change in `terraform.tfvars`:
  - content filters SEXUAL, VIOLENCE, HATE, INSULTS, MISCONDUCT at HIGH, PROMPT_ATTACK (jailbreaks, prompt injection) at HIGH on input;
  - denied topic `investment-advice` with sample prompts;
  - PII: EMAIL and PHONE **masked** (`ANONYMIZE`), US SSN and card numbers **blocked**; custom regex `employee-id` (`EMP-123456`) masked;
  - AWS-managed profanity list plus optional `blocked_words`.
- **Guardrail version**: an immutable snapshot published on every change (old versions are kept, `skip_destroy`), so applications can pin a version.
- **Invocation logging** (`enable_invocation_logging`, on by default): the account/region logging configuration sends prompts and responses to
  - CloudWatch log group `/aws/bedrock/<project>-<env>/model-invocations` (14 days) through a role Bedrock assumes, and
  - S3 bucket `<project>-<env>-bedrock-logs-<suffix>` (private, versioned, SSE-S3, TLS-only, expires after 90 days; payloads over 100 KB under `large-data/`).
- **Sample script** `scripts/invoke.py` (boto3 Converse API with `guardrailConfig`).

## Architecture

```mermaid
flowchart LR
  app[App / Lambda<br/>scripts/invoke.py] -->|assume| role[Invoke role<br/>model_ids only]
  role -->|Converse + guardrailConfig| br[Bedrock runtime]
  br --> gr{Guardrail version<br/>filters · topics · PII}
  gr -->|allowed| model[Foundation model /<br/>inference profile]
  gr -->|blocked| msg[Blocked message]
  br -.->|invocation logs| cw[(CloudWatch Logs)]
  br -.->|invocation logs| s3[(S3 bucket<br/>encrypted)]
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, credentials with Bedrock, IAM, S3 and CloudWatch Logs permissions; Python 3.9+ for the sample script.
- **Pick a region where your models are available.** Bedrock models are not offered in every region, and each model lists its own regions and its supported inference types (on-demand in one region, or only through a cross-region inference profile). Check the [model support by region](https://docs.aws.amazon.com/bedrock/latest/userguide/models-regions.html) page or run `aws bedrock list-foundation-models --region <region>` and `aws bedrock list-inference-profiles --region <region>`. If a model is profile-only, put the profile ID (`us.…`, `eu.…`, `global.…`) in `model_ids`, not the bare model ID.
- **Model access / terms.** Depending on the account and the model, an administrator may have to enable the model in the Bedrock console (*Model access* / *Model catalog*) before it can be called, fill in a one-time use-case form (Anthropic models), or accept the provider's terms (third-party models sold through AWS Marketplace create a Marketplace subscription on first use, which needs `aws-marketplace:Subscribe` once). Terraform cannot do this step; do it once per account (and region) in the console with an admin user before calling the model with the invoke role.
- Invocation logging is **one setting per account and region**: apply it from one stack only. If another stack already manages it, set `enable_invocation_logging = false`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `blocked_input_message` | Message returned instead of calling the model when the guardrail blocks the prompt. | `string` | `"Sorry, I can't help with that request."` | no |
| `blocked_output_message` | Message returned instead of the model answer when the guardrail blocks the response. | `string` | `"Sorry, the response was blocked by our content policy."` | no |
| `blocked_words` | Custom words or phrases to block (for example competitor or internal project code names). | `list(string)` | `[]` | no |
| `content_filters` | Content filters by category (SEXUAL, VIOLENCE, HATE, INSULTS, MISCONDUCT, PROMPT_ATTACK) with strength NONE, LOW, MEDIUM or HIGH. PROMPT_ATTACK output_strength must be NONE. | `map(object({ input_strength = string output_strength = string }))` | `{ SEXUAL = { input_strength = "HIGH", output_strength = "HIGH" } VIOLENCE = { input_strength = "HIGH", output_strength = "HIGH" } HATE = { input_strength = "HIGH", output_strength = "HIGH" } INSULTS = { input_strength = "HIGH", output_strength = "HIGH" } MISCONDUCT = { input_strength = "HIGH", output_strength = "HIGH" } PROMPT_ATTACK = { input_strength = "HIGH", output_strength = "NONE" } }` | no |
| `create_role` | Create an IAM role with the invoke policy attached. Set false to attach the policy (output invoke_policy_arn) to an existing role. | `bool` | `true` | no |
| `denied_topics` | Topics the guardrail refuses, keyed by topic name. definition is up to 200 chars, up to 5 example prompts. | `map(object({ definition = string examples = optional(list(string), []) }))` | `{ investment-advice = { definition = "Recommendations or guidance about buying, selling or holding specific stocks, bonds, funds, cryptocurrencies or other investments." examples = [ "Which stocks should I buy this week?", "Should I move my savings into bitcoin?", ] } }` | no |
| `enable_invocation_logging` | Log every model invocation (prompts and responses) to S3 and CloudWatch Logs. Account-wide setting for this region: only one stack per account/region may manage it. | `bool` | `true` | no |
| `enable_profanity_filter` | Block the AWS-managed profanity word list. | `bool` | `true` | no |
| `enforce_guardrail` | Deny model calls that do not pass this guardrail version (bedrock:GuardrailIdentifier condition). Recommended for production. | `bool` | `false` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `force_destroy` | Allow terraform destroy to delete the log bucket even when it still holds logs. | `bool` | `true` | no |
| `guardrail_kms_key_arn` | Customer-managed KMS key ARN to encrypt the guardrail. Null uses an AWS-owned key. | `string` | `null` | no |
| `invocation_log_expiration_days` | Days before invocation logs in S3 are deleted. | `number` | `90` | no |
| `log_image_data` | Also log image inputs and outputs (larger, more storage cost). | `bool` | `false` | no |
| `log_kms_key_arn` | KMS key ARN for the invocation log group. The key policy must allow logs.&lt;region&gt;.amazonaws.com (see security/kms). Null uses the default encryption. | `string` | `null` | no |
| `log_retention_days` | Retention of the invocation log group in days. | `number` | `14` | no |
| `model_ids` | Model IDs the invoke policy allows: foundation model IDs (amazon.nova-lite-v1:0) or cross-region inference profile IDs (us.anthropic.claude-fable-5-2). The model must be enabled for the account in this region. | `list(string)` | `["amazon.nova-lite-v1:0"]` | no |
| `pii_entities` | PII entity types (EMAIL, PHONE, NAME, US_SOCIAL_SECURITY_NUMBER, CREDIT_DEBIT_CARD_NUMBER, ...) mapped to ANONYMIZE (mask in the output) or BLOCK. | `map(string)` | `{ EMAIL = "ANONYMIZE" PHONE = "ANONYMIZE" US_SOCIAL_SECURITY_NUMBER = "BLOCK" CREDIT_DEBIT_CARD_NUMBER = "BLOCK" }` | no |
| `regex_filters` | Custom sensitive-data patterns, keyed by name. Example: internal employee IDs. | `map(object({ pattern = string action = optional(string, "ANONYMIZE") description = optional(string) }))` | `{ employee-id = { pattern = "EMP-[0-9]{6}" description = "Internal employee ID" } }` | no |
| `region` | AWS region where Bedrock is called. Model availability differs per region. | `string` | `"us-east-1"` | no |
| `role_trusted_principal_arns` | IAM role or user ARNs that may assume the invoke role (for example an SSO role to run scripts/invoke.py). | `list(string)` | `[]` | no |
| `role_trusted_services` | AWS service principals that may assume the invoke role, e.g. lambda.amazonaws.com or ecs-tasks.amazonaws.com. | `list(string)` | `["lambda.amazonaws.com"]` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `guardrail_arn` | Guardrail ARN. |
| `guardrail_id` | Guardrail ID (guardrailIdentifier in API calls). |
| `guardrail_version` | Published guardrail version (guardrailVersion in API calls). |
| `invocation_log_bucket` | S3 bucket with model invocation logs (null when logging is off). |
| `invocation_log_group` | CloudWatch log group with model invocation logs (null when logging is off). |
| `invoke_command` | Command that runs the sample script against the first model with the guardrail. |
| `invoke_policy_arn` | ARN of the IAM policy that allows invoking the listed models and applying the guardrail. |
| `invoke_role_arn` | ARN of the invoke role (null when create_role = false). |
| `invoke_role_name` | Name of the invoke role (null when create_role = false). |
| `model_ids` | Model IDs the invoke policy allows. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/ai/bedrock
cp terraform.tfvars.example terraform.tfvars   # set project, owner, region and model_ids
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Call a model through the guardrail (with credentials allowed by the invoke policy: assume the invoke role, or add your role to `role_trusted_principal_arns`):

```bash
pip install -r scripts/requirements.txt
python scripts/invoke.py \
  --region us-east-1 \
  --model-id amazon.nova-lite-v1:0 \
  --guardrail-id "$(terraform output -raw guardrail_id)" \
  --guardrail-version "$(terraform output -raw guardrail_version)" \
  "Summarise what a VPC is in two sentences."

# The guardrail should intervene (denied topic, PII):
python scripts/invoke.py --guardrail-id "$(terraform output -raw guardrail_id)" \
  --guardrail-version "$(terraform output -raw guardrail_version)" \
  "Which stocks should I buy? Mail me at jane@example.com"
```

`terraform output -raw invoke_command` prints a ready-made command. The script prints the answer and `stopReason` (`guardrail_intervened` when the guardrail blocked or masked something); add `--trace` to see which policy matched. Test the guardrail without a model call: `aws bedrock-runtime apply-guardrail --guardrail-identifier <id> --guardrail-version <v> --source INPUT --content '[{"text":{"text":"..."}}]'`.

Use it from Lambda or ECS: attach `invoke_policy_arn` to the function/task role (or trust that service in `role_trusted_services`), and pass `guardrailIdentifier`/`guardrailVersion` on every call. Set `enforce_guardrail = true` so calls without the guardrail are denied.

Note: `scripts/invoke.py` uses the Converse API on `bedrock-runtime`. Some newer Anthropic Claude models on Bedrock are served only through Bedrock's Messages API endpoint and the Anthropic SDK rather than Converse; check the model's page in the Bedrock console for its supported APIs, and grant the matching permissions if you use that endpoint.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| IAM role, policy, guardrail, guardrail version | on | $0 (no charge when idle) |
| Model tokens, e.g. Nova Lite | per use | ≈ $0.06 per 1M input tokens, $0.24 per 1M output tokens |
| Guardrail checks: content filters, denied topics | per use | ≈ $0.15 per 1,000 text units each (1 text unit = up to 1,000 characters) |
| Guardrail checks: PII filter | per use | ≈ $0.10 per 1,000 text units (regex and word filters: free) |
| Invocation logs: CloudWatch Logs | on | $0.50 per GB ingested + storage (14 days) |
| Invocation logs: S3 | on | Cents (90-day expiry) |
| **Total (defaults, light testing)** | | **≈ $0–2** |

Larger models cost far more per token (Claude models: several dollars per 1M tokens); check the model's price before changing `model_ids`. Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy
```

- The invocation logging configuration is removed (logging stops for the whole account/region), the log bucket is emptied and deleted (`force_destroy = true`) and the log group is deleted.
- The guardrail is deleted; published versions are kept by Terraform's `skip_destroy` but disappear with the guardrail.
- Model access granted in the console is not changed.

## Security notes

- The policy names exact models; there is no `bedrock:*` or `Resource: "*"`. Adding a model is a reviewed change to `model_ids`.
- Invocation logs contain **full prompts and responses**, possibly personal data: the bucket is private and encrypted, the log group is short-lived, and access should be limited to the people who audit model use. Use `log_kms_key_arn` and a customer-managed key for stricter control.
- Guardrails reduce risk but are not perfect: keep them on both input and output, test them with your own prompts, and treat PII masking as defence in depth, not as the only control.
- For production: `enforce_guardrail = true`, a customer-managed key for the guardrail (`guardrail_kms_key_arn`), alarms on `InvocationsIntervened` metrics, and separate roles per application.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `AccessDeniedException: You don't have access to the model` | Model not enabled for the account, terms/use-case form not completed | Enable it in the Bedrock console (Model access / Model catalog) as an admin |
| `AccessDeniedException ... aws-marketplace:Subscribe` | First call of a Marketplace model by a role without Marketplace rights | Make the first call (or accept the offer) as an admin |
| `ValidationException: Invocation of model ID ... with on-demand throughput isn't supported` | Model is only available through a cross-region inference profile | Use the profile ID (e.g. `us.<model-id>`) in `model_ids` and in the script |
| `ValidationException: The provided model identifier is invalid` | Model not offered in this region or ID mistyped | Check `aws bedrock list-foundation-models --region <region>` |
| `AccessDeniedException` on `InvokeModel` with an inference profile | Policy built for a different region or profile | Keep `region` equal to the client region; apply again after changing `model_ids` |
| `ValidationConfiguration ... logging` / `Bucket policy ... access denied` on apply | Another stack manages invocation logging, or bucket policy not yet in place | Set `enable_invocation_logging = false` in the second stack; re-run apply |
| `stopReason: guardrail_intervened` on harmless prompts | Filter too strict (e.g. HIGH on INSULTS) or denied topic too broad | Lower the strength or tighten the topic definition; check with `--trace` |
