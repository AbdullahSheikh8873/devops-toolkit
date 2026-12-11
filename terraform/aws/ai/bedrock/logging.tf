# ---------------------------------------------------------------------------
# Model invocation logging (account-wide setting for this region)
# ---------------------------------------------------------------------------
resource "random_id" "suffix" {
  count = var.enable_invocation_logging ? 1 : 0

  byte_length = 3
}

resource "aws_s3_bucket" "invocation_logs" {
  #checkov:skip=CKV_AWS_18:Access logging needs a second log bucket; out of scope for an invocation log bucket.
  #checkov:skip=CKV_AWS_144:Cross-region replication doubles cost; out of scope for invocation logs.
  #checkov:skip=CKV_AWS_145:SSE-S3 so Bedrock needs no KMS key policy; prompts and responses are still encrypted at rest.
  #checkov:skip=CKV2_AWS_62:Event notifications are not needed for a log bucket.
  count = var.enable_invocation_logging ? 1 : 0

  bucket        = "${local.name_prefix}-bedrock-logs-${random_id.suffix[0].hex}"
  force_destroy = var.force_destroy

  tags = {
    Name = "${local.name_prefix}-bedrock-logs"
  }
}

resource "aws_s3_bucket_ownership_controls" "invocation_logs" {
  count = var.enable_invocation_logging ? 1 : 0

  bucket = aws_s3_bucket.invocation_logs[0].id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "invocation_logs" {
  count = var.enable_invocation_logging ? 1 : 0

  bucket                  = aws_s3_bucket.invocation_logs[0].id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "invocation_logs" {
  count = var.enable_invocation_logging ? 1 : 0

  bucket = aws_s3_bucket.invocation_logs[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "invocation_logs" {
  count = var.enable_invocation_logging ? 1 : 0

  bucket = aws_s3_bucket.invocation_logs[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "invocation_logs" {
  count = var.enable_invocation_logging ? 1 : 0

  bucket = aws_s3_bucket.invocation_logs[0].id

  rule {
    id     = "expire-logs"
    status = "Enabled"

    filter {}

    expiration {
      days = var.invocation_log_expiration_days
    }

    noncurrent_version_expiration {
      noncurrent_days = 7
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }

  depends_on = [aws_s3_bucket_versioning.invocation_logs]
}

data "aws_iam_policy_document" "invocation_logs_bucket" {
  count = var.enable_invocation_logging ? 1 : 0

  statement {
    sid       = "AllowBedrockLogDelivery"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.invocation_logs[0].arn}/AWSLogs/${local.account_id}/BedrockModelInvocationLogs/*"]

    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:${local.partition}:bedrock:${var.region}:${local.account_id}:*"]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.invocation_logs[0].arn, "${aws_s3_bucket.invocation_logs[0].arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "invocation_logs" {
  count = var.enable_invocation_logging ? 1 : 0

  bucket = aws_s3_bucket.invocation_logs[0].id
  policy = data.aws_iam_policy_document.invocation_logs_bucket[0].json

  depends_on = [aws_s3_bucket_public_access_block.invocation_logs]
}

resource "aws_cloudwatch_log_group" "invocation_logs" {
  #checkov:skip=CKV_AWS_338:1-year retention is a cost decision; log_retention_days sets it (14 days by default).
  #checkov:skip=CKV_AWS_158:CloudWatch Logs encrypts with an AWS-owned key by default; log_kms_key_arn adds a customer-managed key.
  count = var.enable_invocation_logging ? 1 : 0

  name              = "/aws/bedrock/${local.name_prefix}/model-invocations"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.log_kms_key_arn
}

data "aws_iam_policy_document" "bedrock_logging_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:${local.partition}:bedrock:${var.region}:${local.account_id}:*"]
    }
  }
}

resource "aws_iam_role" "bedrock_logging" {
  count = var.enable_invocation_logging ? 1 : 0

  name               = "${local.name_prefix}-bedrock-logging"
  description        = "Lets Bedrock write model invocation logs to CloudWatch Logs."
  assume_role_policy = data.aws_iam_policy_document.bedrock_logging_assume.json
}

data "aws_iam_policy_document" "bedrock_logging" {
  count = var.enable_invocation_logging ? 1 : 0

  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.invocation_logs[0].arn}:log-stream:*"]
  }
}

resource "aws_iam_role_policy" "bedrock_logging" {
  count = var.enable_invocation_logging ? 1 : 0

  name   = "write-invocation-logs"
  role   = aws_iam_role.bedrock_logging[0].id
  policy = data.aws_iam_policy_document.bedrock_logging[0].json
}

resource "aws_bedrock_model_invocation_logging_configuration" "this" {
  count = var.enable_invocation_logging ? 1 : 0

  logging_config {
    text_data_delivery_enabled      = true
    image_data_delivery_enabled     = var.log_image_data
    embedding_data_delivery_enabled = false
    video_data_delivery_enabled     = false

    cloudwatch_config {
      log_group_name = aws_cloudwatch_log_group.invocation_logs[0].name
      role_arn       = aws_iam_role.bedrock_logging[0].arn

      # Requests/responses over 100 KB (or binary data) go to S3 instead.
      large_data_delivery_s3_config {
        bucket_name = aws_s3_bucket.invocation_logs[0].id
        key_prefix  = "large-data"
      }
    }

    s3_config {
      bucket_name = aws_s3_bucket.invocation_logs[0].id
    }
  }

  depends_on = [
    aws_s3_bucket_policy.invocation_logs,
    aws_iam_role_policy.bedrock_logging,
  ]
}
