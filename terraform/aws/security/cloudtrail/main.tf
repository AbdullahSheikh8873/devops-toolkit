data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"
  trail_name  = "${local.name_prefix}-trail"
  bucket_name = "${local.name_prefix}-cloudtrail-${random_id.suffix.hex}"
  account_id  = data.aws_caller_identity.current.account_id
  partition   = data.aws_partition.current.partition

  # Built from parts so the bucket policy does not depend on the trail (no cycle).
  trail_arn = "arn:${local.partition}:cloudtrail:${var.region}:${local.account_id}:trail/${local.trail_name}"

  log_prefix = var.s3_key_prefix == null ? "AWSLogs/${local.account_id}" : "${var.s3_key_prefix}/AWSLogs/${local.account_id}"
}

# Bucket names are global: a short random suffix avoids collisions.
resource "random_id" "suffix" {
  byte_length = 3
}

# ---------------------------------------------------------------------------
# Log bucket
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "logs" {
  #checkov:skip=CKV_AWS_18:Server access logging needs a second log bucket; add one for CIS 3.6 compliance in production.
  #checkov:skip=CKV_AWS_144:Cross-region replication doubles cost; the trail itself is multi-region.
  #checkov:skip=CKV_AWS_145:SSE-S3 is the free default; kms_key_arn encrypts log files with SSE-KMS.
  #checkov:skip=CKV2_AWS_62:Event notifications are not needed for an audit log bucket.
  bucket        = local.bucket_name
  force_destroy = var.force_destroy

  tags = {
    Name = local.bucket_name
  }
}

resource "aws_s3_bucket_ownership_controls" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "logs" {
  bucket = aws_s3_bucket.logs.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "logs" {
  bucket = aws_s3_bucket.logs.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = var.kms_key_arn == null ? "AES256" : "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = var.kms_key_arn != null
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    id     = "archive-and-expire"
    status = "Enabled"

    filter {}

    dynamic "transition" {
      for_each = var.log_transition_to_glacier_days > 0 ? [1] : []

      content {
        days          = var.log_transition_to_glacier_days
        storage_class = "GLACIER_IR"
      }
    }

    dynamic "expiration" {
      for_each = var.log_expiration_days > 0 ? [1] : []

      content {
        days = var.log_expiration_days
      }
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.logs]
}

# Bucket policy as documented by CloudTrail, limited to this trail (aws:SourceArn).
data "aws_iam_policy_document" "logs_bucket" {
  statement {
    sid       = "AWSCloudTrailAclCheck"
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.logs.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "AWSCloudTrailWrite"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.logs.arn}/${local.log_prefix}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.logs.arn, "${aws_s3_bucket.logs.arn}/*"]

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

  # Audit logs are evidence: nobody may delete log files while they are kept.
  dynamic "statement" {
    for_each = var.deny_log_deletion ? [1] : []

    content {
      sid       = "DenyLogFileDeletion"
      effect    = "Deny"
      actions   = ["s3:DeleteObject", "s3:DeleteObjectVersion"]
      resources = ["${aws_s3_bucket.logs.arn}/*"]

      principals {
        type        = "*"
        identifiers = ["*"]
      }
    }
  }
}

resource "aws_s3_bucket_policy" "logs" {
  bucket = aws_s3_bucket.logs.id
  policy = data.aws_iam_policy_document.logs_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.logs]
}

# ---------------------------------------------------------------------------
# CloudWatch Logs delivery (for metric filters and alarms)
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "trail" {
  #checkov:skip=CKV_AWS_338:The S3 bucket is the long-term archive; the log group is for near-real-time alerts (cloudwatch_log_retention_days, 90 by default).
  #checkov:skip=CKV_AWS_158:CloudWatch Logs encrypts with an AWS-owned key by default; cloudwatch_kms_key_arn adds a customer-managed key.
  count = var.enable_cloudwatch_logs ? 1 : 0

  name              = "/aws/cloudtrail/${local.trail_name}"
  retention_in_days = var.cloudwatch_log_retention_days
  kms_key_id        = var.cloudwatch_kms_key_arn
}

data "aws_iam_policy_document" "cloudtrail_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }
}

resource "aws_iam_role" "cloudtrail_logs" {
  count = var.enable_cloudwatch_logs ? 1 : 0

  name               = "${local.trail_name}-cloudwatch"
  description        = "Lets the ${local.trail_name} trail write to its CloudWatch log group."
  assume_role_policy = data.aws_iam_policy_document.cloudtrail_assume.json
}

data "aws_iam_policy_document" "cloudtrail_logs" {
  count = var.enable_cloudwatch_logs ? 1 : 0

  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.trail[0].arn}:log-stream:*"]
  }
}

resource "aws_iam_role_policy" "cloudtrail_logs" {
  count = var.enable_cloudwatch_logs ? 1 : 0

  name   = "write-trail-log-group"
  role   = aws_iam_role.cloudtrail_logs[0].id
  policy = data.aws_iam_policy_document.cloudtrail_logs[0].json
}

# ---------------------------------------------------------------------------
# Trail
# ---------------------------------------------------------------------------
resource "aws_cloudtrail" "this" {
  #checkov:skip=CKV_AWS_35:SSE-S3 by default so no key policy is needed; kms_key_arn turns on SSE-KMS for log files.
  #checkov:skip=CKV_AWS_252:SNS notifications for every log file are rarely useful; alert through CloudWatch Logs metric filters instead.
  name                          = local.trail_name
  s3_bucket_name                = aws_s3_bucket.logs.id
  s3_key_prefix                 = var.s3_key_prefix
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true
  enable_logging                = var.enable_logging
  kms_key_id                    = var.kms_key_arn

  cloud_watch_logs_group_arn = var.enable_cloudwatch_logs ? "${aws_cloudwatch_log_group.trail[0].arn}:*" : null
  cloud_watch_logs_role_arn  = var.enable_cloudwatch_logs ? aws_iam_role.cloudtrail_logs[0].arn : null

  # Management events (read + write, all services) are always recorded.
  advanced_event_selector {
    name = "Management events"

    field_selector {
      field  = "eventCategory"
      equals = ["Management"]
    }
  }

  # Optional S3 object-level (data) events: all buckets, or only the listed ones.
  dynamic "advanced_event_selector" {
    for_each = var.enable_s3_data_events ? [1] : []

    content {
      name = "S3 data events"

      field_selector {
        field  = "eventCategory"
        equals = ["Data"]
      }

      field_selector {
        field  = "resources.type"
        equals = ["AWS::S3::Object"]
      }

      # Listed buckets only, or every bucket except the trail's own (it would log its own log writes).
      field_selector {
        field           = "resources.ARN"
        starts_with     = length(var.s3_data_event_bucket_arns) > 0 ? [for b in var.s3_data_event_bucket_arns : "${b}/"] : null
        not_starts_with = length(var.s3_data_event_bucket_arns) > 0 ? null : ["${aws_s3_bucket.logs.arn}/"]
      }

      dynamic "field_selector" {
        for_each = var.s3_data_events_write_only ? [1] : []

        content {
          field  = "readOnly"
          equals = ["false"]
        }
      }
    }
  }

  dynamic "insight_selector" {
    for_each = var.enable_insights ? ["ApiCallRateInsight", "ApiErrorRateInsight"] : []

    content {
      insight_type = insight_selector.value
    }
  }

  tags = {
    Name = local.trail_name
  }

  depends_on = [
    aws_s3_bucket_policy.logs,
    aws_iam_role_policy.cloudtrail_logs,
  ]
}
