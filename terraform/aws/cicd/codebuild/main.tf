data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  name_prefix  = "${var.project}-${var.environment}"
  project_name = "${local.name_prefix}-${var.name}"
  account_id   = data.aws_caller_identity.current.account_id
  partition    = data.aws_partition.current.partition

  # <account>.dkr.ecr.<region>.amazonaws.com/<repository>
  ecr_host       = split("/", var.ecr_repository_url)[0]
  ecr_repository = join("/", slice(split("/", var.ecr_repository_url), 1, length(split("/", var.ecr_repository_url))))
  ecr_account    = split(".", local.ecr_host)[0]
  ecr_region     = split(".", local.ecr_host)[3]
  ecr_repo_arn   = "arn:${local.partition}:ecr:${local.ecr_region}:${local.ecr_account}:repository/${local.ecr_repository}"

  is_pipeline_source = var.source_type == "CODEPIPELINE"
}

# Unique name for the optional cache bucket.
resource "random_id" "suffix" {
  count = var.enable_s3_cache ? 1 : 0

  byte_length = 3
}

# ---------------------------------------------------------------------------
# Logs
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "this" {
  #checkov:skip=CKV_AWS_338:1-year retention is a cost decision; log_retention_days sets it (14 days by default).
  #checkov:skip=CKV_AWS_158:CloudWatch Logs encrypts with an AWS-owned key by default; log_kms_key_arn adds a customer-managed key.
  name              = "/aws/codebuild/${local.project_name}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.log_kms_key_arn
}

# ---------------------------------------------------------------------------
# Optional S3 cache (shared across build hosts; LOCAL cache is used otherwise)
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "cache" {
  #checkov:skip=CKV_AWS_18:Access logging is not useful for a disposable build cache.
  #checkov:skip=CKV_AWS_21:Cache objects are disposable and overwritten; versioning would only add cost.
  #checkov:skip=CKV_AWS_144:Cross-region replication is pointless for a build cache.
  #checkov:skip=CKV_AWS_145:SSE-S3 is sufficient for build cache layers; no customer data is stored.
  #checkov:skip=CKV2_AWS_62:Event notifications are not needed for a build cache.
  count = var.enable_s3_cache ? 1 : 0

  bucket        = "${local.project_name}-cache-${random_id.suffix[0].hex}"
  force_destroy = true # cache content is disposable

  tags = {
    Name = "${local.project_name}-cache"
  }
}

resource "aws_s3_bucket_public_access_block" "cache" {
  count = var.enable_s3_cache ? 1 : 0

  bucket                  = aws_s3_bucket.cache[0].id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "cache" {
  count = var.enable_s3_cache ? 1 : 0

  bucket = aws_s3_bucket.cache[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "cache" {
  count = var.enable_s3_cache ? 1 : 0

  bucket = aws_s3_bucket.cache[0].id

  rule {
    id     = "expire-cache"
    status = "Enabled"

    filter {}

    expiration {
      days = var.s3_cache_expiration_days
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}

data "aws_iam_policy_document" "cache_bucket" {
  count = var.enable_s3_cache ? 1 : 0

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.cache[0].arn, "${aws_s3_bucket.cache[0].arn}/*"]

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

resource "aws_s3_bucket_policy" "cache" {
  count = var.enable_s3_cache ? 1 : 0

  bucket = aws_s3_bucket.cache[0].id
  policy = data.aws_iam_policy_document.cache_bucket[0].json

  depends_on = [aws_s3_bucket_public_access_block.cache]
}

# ---------------------------------------------------------------------------
# Project
# ---------------------------------------------------------------------------
resource "aws_codebuild_project" "this" {
  #checkov:skip=CKV_AWS_316:Privileged mode is required to run the Docker daemon for image builds; privileged_mode = false for non-Docker builds.
  #checkov:skip=CKV_AWS_147:Artifacts use the AWS-managed aws/s3 key by default; encryption_key_arn switches to a customer-managed key.
  name           = local.project_name
  description    = "Builds a Docker image and pushes it to ${var.ecr_repository_url}."
  service_role   = aws_iam_role.this.arn
  build_timeout  = var.build_timeout_minutes
  queued_timeout = var.queued_timeout_minutes
  encryption_key = var.encryption_key_arn

  source {
    type            = var.source_type
    location        = local.is_pipeline_source ? null : var.source_location
    buildspec       = var.buildspec
    git_clone_depth = local.is_pipeline_source ? null : 1

    dynamic "auth" {
      for_each = !local.is_pipeline_source && var.github_connection_arn != null ? [1] : []

      content {
        type     = "CODECONNECTIONS"
        resource = var.github_connection_arn
      }
    }
  }

  source_version = local.is_pipeline_source ? null : var.source_version

  artifacts {
    type = local.is_pipeline_source ? "CODEPIPELINE" : "NO_ARTIFACTS"
  }

  environment {
    type                        = var.environment_type
    compute_type                = var.compute_type
    image                       = var.build_image
    image_pull_credentials_type = "CODEBUILD"
    privileged_mode             = var.privileged_mode

    environment_variable {
      name  = "ECR_REPOSITORY_URL"
      value = var.ecr_repository_url
    }

    environment_variable {
      name  = "ECR_REGISTRY"
      value = local.ecr_host
    }

    environment_variable {
      name  = "CONTAINER_NAME"
      value = var.container_name
    }

    environment_variable {
      name  = "DOCKERFILE_PATH"
      value = var.dockerfile_path
    }

    dynamic "environment_variable" {
      for_each = var.environment_variables

      content {
        name  = environment_variable.key
        value = environment_variable.value
      }
    }

    # Values resolved by CodeBuild at build time; only the parameter names live here.
    dynamic "environment_variable" {
      for_each = var.parameter_store_variables

      content {
        name  = environment_variable.key
        value = environment_variable.value
        type  = "PARAMETER_STORE"
      }
    }
  }

  cache {
    type     = var.enable_s3_cache ? "S3" : "LOCAL"
    location = var.enable_s3_cache ? "${aws_s3_bucket.cache[0].bucket}/cache" : null
    modes    = var.enable_s3_cache ? null : ["LOCAL_DOCKER_LAYER_CACHE", "LOCAL_SOURCE_CACHE"]
  }

  logs_config {
    cloudwatch_logs {
      status     = "ENABLED"
      group_name = aws_cloudwatch_log_group.this.name
    }

    s3_logs {
      status = "DISABLED"
    }
  }

  dynamic "vpc_config" {
    for_each = var.vpc_id != null ? [1] : []

    content {
      vpc_id             = var.vpc_id
      subnets            = var.subnet_ids
      security_group_ids = var.security_group_ids
    }
  }

  tags = {
    Name = local.project_name
  }

  depends_on = [aws_iam_role_policy.this]
}
