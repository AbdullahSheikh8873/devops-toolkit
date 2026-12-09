locals {
  name_prefix          = "${var.project}-${var.environment}"
  replication_group_id = "${local.name_prefix}-${var.engine}"

  engine_version = coalesce(var.engine_version, var.engine == "valkey" ? "8.0" : "7.1")
  failover       = var.num_cache_clusters > 1
}

# ---------------------------------------------------------------------------
# Auth token in Secrets Manager
# ---------------------------------------------------------------------------
# ElastiCache auth tokens: 16-128 printable chars, no @ " / or spaces.
resource "random_password" "auth_token" {
  length           = 64
  special          = true
  override_special = "!&#$^<>-"
}

resource "aws_secretsmanager_secret" "auth" {
  #checkov:skip=CKV2_AWS_57:Rotating an ElastiCache auth token needs a custom Lambda and a client-side rollout; rotate by tainting random_password.auth_token (auth_token_update_strategy = ROTATE keeps old clients working).
  #checkov:skip=CKV_AWS_149:Encrypted with the aws/secretsmanager key by default; kms_key_arn switches to a customer-managed key.
  name                    = "${local.replication_group_id}-auth"
  description             = "Auth token and endpoint of the ${local.replication_group_id} cache"
  kms_key_id              = var.kms_key_arn
  recovery_window_in_days = var.secret_recovery_window_in_days
}

resource "aws_secretsmanager_secret_version" "auth" {
  secret_id = aws_secretsmanager_secret.auth.id
  secret_string = jsonencode({
    auth_token = random_password.auth_token.result
    host       = aws_elasticache_replication_group.this.primary_endpoint_address
    port       = var.port
    url        = "rediss://:${urlencode(random_password.auth_token.result)}@${aws_elasticache_replication_group.this.primary_endpoint_address}:${var.port}"
  })
}

# ---------------------------------------------------------------------------
# Subnet group and optional slow log
# ---------------------------------------------------------------------------
resource "aws_elasticache_subnet_group" "this" {
  name        = local.replication_group_id
  description = "Subnets of ${local.replication_group_id}"
  subnet_ids  = var.subnet_ids
}

resource "aws_cloudwatch_log_group" "slow" {
  #checkov:skip=CKV_AWS_338:1-year retention is a cost decision; log_retention_days sets it (14 days by default).
  #checkov:skip=CKV_AWS_158:CloudWatch Logs encrypts with an AWS-owned key by default.
  count = var.enable_slow_log ? 1 : 0

  name              = "/aws/elasticache/${local.replication_group_id}/slow-log"
  retention_in_days = var.log_retention_days
}

# ---------------------------------------------------------------------------
# Replication group (cluster mode disabled: 1 primary + optional replicas)
# ---------------------------------------------------------------------------
resource "aws_elasticache_replication_group" "this" {
  replication_group_id = local.replication_group_id
  description          = "${var.engine} cache for ${local.name_prefix}"
  engine               = var.engine
  engine_version       = local.engine_version
  node_type            = var.node_type
  port                 = var.port
  parameter_group_name = var.parameter_group_name

  num_cache_clusters         = var.num_cache_clusters
  automatic_failover_enabled = local.failover
  multi_az_enabled           = var.enable_multi_az

  subnet_group_name  = aws_elasticache_subnet_group.this.name
  security_group_ids = var.security_group_ids

  at_rest_encryption_enabled = true
  kms_key_id                 = var.kms_key_arn
  transit_encryption_enabled = true
  auth_token                 = random_password.auth_token.result
  auth_token_update_strategy = "ROTATE"

  snapshot_retention_limit   = var.snapshot_retention_limit
  snapshot_window            = var.snapshot_window
  maintenance_window         = var.maintenance_window
  auto_minor_version_upgrade = true
  apply_immediately          = var.apply_immediately

  dynamic "log_delivery_configuration" {
    for_each = var.enable_slow_log ? [1] : []

    content {
      destination      = aws_cloudwatch_log_group.slow[0].name
      destination_type = "cloudwatch-logs"
      log_format       = "json"
      log_type         = "slow-log"
    }
  }

  tags = {
    Name = local.replication_group_id
  }
}
