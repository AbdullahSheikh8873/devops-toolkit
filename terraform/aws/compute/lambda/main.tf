locals {
  name_prefix   = "${var.project}-${var.environment}"
  function_name = "${local.name_prefix}-${var.name}"
  source_dir    = coalesce(var.source_dir, "${path.module}/src")
  in_vpc        = length(var.subnet_ids) > 0
}

# Zipped on every plan; the hash makes Lambda update only when the code changes.
data "archive_file" "this" {
  type        = "zip"
  source_dir  = local.source_dir
  output_path = "${path.module}/.build/${local.function_name}.zip"
  excludes    = ["__pycache__", "**/__pycache__/**", "**/*.pyc"]
}

# Created before the function so Lambda cannot create it first without retention.
resource "aws_cloudwatch_log_group" "this" {
  #checkov:skip=CKV_AWS_338:1-year retention is a cost decision; log_retention_days sets it (14 days by default).
  #checkov:skip=CKV_AWS_158:CloudWatch Logs encrypts with an AWS-owned key by default; log_kms_key_arn adds a customer-managed key.
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.log_kms_key_arn
}

resource "aws_lambda_function" "this" {
  #checkov:skip=CKV_AWS_50:X-Ray tracing is opt-in to keep the default free; set tracing_mode = "Active".
  #checkov:skip=CKV_AWS_116:A dead-letter target only applies to async invocations; dead_letter_target_arn sets one.
  #checkov:skip=CKV_AWS_117:VPC access is optional; set subnet_ids only when the function must reach private resources.
  #checkov:skip=CKV_AWS_173:Environment variables are encrypted with the AWS-managed key by default; kms_key_arn adds a customer-managed key.
  #checkov:skip=CKV_AWS_272:Code signing needs an AWS Signer profile; out of scope for a template that zips local code.
  function_name                  = local.function_name
  description                    = "Sample Python function managed by Terraform."
  role                           = aws_iam_role.this.arn
  runtime                        = var.runtime
  handler                        = var.handler
  architectures                  = [var.architecture]
  memory_size                    = var.memory_size
  timeout                        = var.timeout
  filename                       = data.archive_file.this.output_path
  source_code_hash               = data.archive_file.this.output_base64sha256
  reserved_concurrent_executions = var.reserved_concurrent_executions
  kms_key_arn                    = var.kms_key_arn

  dynamic "environment" {
    for_each = length(var.environment_variables) > 0 ? [1] : []

    content {
      variables = var.environment_variables
    }
  }

  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.this.name
  }

  tracing_config {
    mode = var.tracing_mode
  }

  dynamic "dead_letter_config" {
    for_each = var.dead_letter_target_arn == null ? [] : [1]

    content {
      target_arn = var.dead_letter_target_arn
    }
  }

  dynamic "vpc_config" {
    for_each = local.in_vpc ? [1] : []

    content {
      subnet_ids         = var.subnet_ids
      security_group_ids = var.security_group_ids
    }
  }

  depends_on = [
    aws_iam_role_policy.logs,
    aws_iam_role_policy_attachment.vpc,
  ]
}

# ---------------------------------------------------------------------------
# Optional Function URL
# ---------------------------------------------------------------------------
resource "aws_lambda_function_url" "this" {
  count = var.enable_function_url ? 1 : 0

  function_name      = aws_lambda_function.this.function_name
  authorization_type = var.function_url_auth_type

  dynamic "cors" {
    for_each = var.function_url_cors == null ? [] : [var.function_url_cors]

    content {
      allow_origins = cors.value.allow_origins
      allow_methods = cors.value.allow_methods
      allow_headers = cors.value.allow_headers
      max_age       = cors.value.max_age
    }
  }
}

# A public URL needs both permissions: lambda:InvokeFunctionUrl and
# lambda:InvokeFunction limited to calls that come through the Function URL.
resource "aws_lambda_permission" "public_url" {
  count = var.enable_function_url && var.function_url_auth_type == "NONE" ? 1 : 0

  statement_id           = "AllowPublicFunctionUrl"
  action                 = "lambda:InvokeFunctionUrl"
  function_name          = aws_lambda_function.this.function_name
  principal              = "*"
  function_url_auth_type = "NONE"
}

resource "aws_lambda_permission" "public_url_invoke" {
  count = var.enable_function_url && var.function_url_auth_type == "NONE" ? 1 : 0

  statement_id             = "AllowPublicFunctionUrlInvoke"
  action                   = "lambda:InvokeFunction"
  function_name            = aws_lambda_function.this.function_name
  principal                = "*"
  invoked_via_function_url = true
}
