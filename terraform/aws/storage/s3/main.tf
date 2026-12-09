locals {
  name_prefix = "${var.project}-${var.environment}"
  bucket_name = coalesce(var.bucket_name, "${local.name_prefix}-${var.name}-${random_id.suffix.hex}")
  use_kms     = var.sse_algorithm != "AES256"
  lc          = var.lifecycle_rule
}

# Bucket names are global: a short random suffix avoids collisions.
resource "random_id" "suffix" {
  byte_length = 3
}

# ---------------------------------------------------------------------------
# Bucket
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "this" {
  #checkov:skip=CKV_AWS_18:Server access logging needs a second log bucket; use CloudTrail data events (security/cloudtrail) or add a log bucket for production.
  #checkov:skip=CKV_AWS_144:Cross-region replication doubles storage cost; see the README replication note.
  #checkov:skip=CKV_AWS_145:SSE-S3 is the free default; sse_algorithm = "aws:kms" with kms_key_arn switches to SSE-KMS.
  #checkov:skip=CKV2_AWS_62:Event notifications depend on the consumer (Lambda, SQS, EventBridge) and are added by the user.
  bucket        = local.bucket_name
  force_destroy = var.force_destroy

  tags = {
    Name = local.bucket_name
  }
}

# ACLs off: access is controlled by IAM and the bucket policy only.
resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# The website variant needs a public bucket policy; ACLs stay blocked either way.
resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = var.enable_website ? false : true
  restrict_public_buckets = var.enable_website ? false : true
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    status = var.enable_versioning ? "Enabled" : "Suspended"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = var.sse_algorithm
      kms_master_key_id = local.use_kms ? var.kms_key_arn : null
    }
    # S3 Bucket Keys cut KMS request costs by ~99% (not supported with DSSE-KMS).
    bucket_key_enabled = var.sse_algorithm == "aws:kms"
  }
}

# ---------------------------------------------------------------------------
# Lifecycle: STANDARD -> STANDARD_IA -> Glacier, old versions expire
# ---------------------------------------------------------------------------
resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    id     = "tiering-and-expiry"
    status = local.lc.enabled ? "Enabled" : "Disabled"

    filter {
      prefix = local.lc.prefix
    }

    dynamic "transition" {
      for_each = local.lc.transition_to_ia_days > 0 ? [1] : []

      content {
        days          = local.lc.transition_to_ia_days
        storage_class = "STANDARD_IA"
      }
    }

    dynamic "transition" {
      for_each = local.lc.transition_to_glacier_days > 0 ? [1] : []

      content {
        days          = local.lc.transition_to_glacier_days
        storage_class = local.lc.glacier_storage_class
      }
    }

    dynamic "expiration" {
      for_each = local.lc.expiration_days > 0 ? [1] : []

      content {
        days = local.lc.expiration_days
      }
    }

    dynamic "noncurrent_version_expiration" {
      for_each = local.lc.noncurrent_version_expiration_days > 0 ? [1] : []

      content {
        noncurrent_days = local.lc.noncurrent_version_expiration_days
      }
    }

  }

  # Bucket-wide, whatever the tiering prefix: unfinished multipart uploads are billed but invisible in listings.
  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = local.lc.abort_incomplete_multipart_days
    }
  }

  # Lifecycle rules on versioned buckets need versioning to exist first.
  depends_on = [aws_s3_bucket_versioning.this]
}

# ---------------------------------------------------------------------------
# Bucket policy: TLS only (+ public read for the website variant)
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "bucket" {
  # The S3 website endpoint speaks plain HTTP, so in website mode anonymous
  # GetObject is exempt; every write, delete and API call still needs TLS.
  statement {
    sid         = "DenyInsecureTransport"
    effect      = "Deny"
    actions     = var.enable_website ? null : ["s3:*"]
    not_actions = var.enable_website ? ["s3:GetObject"] : null
    resources   = [aws_s3_bucket.this.arn, "${aws_s3_bucket.this.arn}/*"]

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

  statement {
    sid       = "DenyOutdatedTLS"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.this.arn, "${aws_s3_bucket.this.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "NumericLessThan"
      variable = "s3:TlsVersion"
      values   = ["1.2"]
    }
  }

  dynamic "statement" {
    for_each = var.enable_website ? [1] : []

    content {
      sid       = "PublicReadForStaticWebsite"
      actions   = ["s3:GetObject"]
      resources = ["${aws_s3_bucket.this.arn}/*"]

      principals {
        type        = "*"
        identifiers = ["*"]
      }
    }
  }
}

resource "aws_s3_bucket_policy" "this" {
  bucket = aws_s3_bucket.this.id
  policy = data.aws_iam_policy_document.bucket.json

  # A bucket policy can be rejected while public access block settings are still being applied.
  depends_on = [aws_s3_bucket_public_access_block.this]
}
