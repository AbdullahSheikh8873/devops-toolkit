locals {
  name_prefix = "${var.project}-${var.environment}"
  identifier  = "${local.name_prefix}-${var.engine}"
  is_postgres = var.engine == "postgres"

  engine_version = coalesce(var.engine_version, local.is_postgres ? "17" : "8.4")
  # Parameter group family: postgres17, mysql8.4, mysql8.0 ...
  family = local.is_postgres ? "postgres${split(".", local.engine_version)[0]}" : "mysql${join(".", slice(split(".", local.engine_version), 0, 2))}"
  port   = coalesce(var.port, local.is_postgres ? 5432 : 3306)

  logs_exports = coalesce(var.cloudwatch_logs_exports, local.is_postgres ? ["postgresql"] : ["error", "slowquery"])

  # Secure, low-cost defaults; var.parameters overrides them by name.
  default_parameters = local.is_postgres ? [
    { name = "rds.force_ssl", value = "1", apply_method = "pending-reboot" },
    { name = "log_min_duration_statement", value = "1000", apply_method = "immediate" }, # log queries slower than 1 s
    ] : [
    { name = "require_secure_transport", value = "ON", apply_method = "immediate" },
    { name = "slow_query_log", value = "1", apply_method = "immediate" },
    { name = "long_query_time", value = "1", apply_method = "immediate" },
    { name = "log_output", value = "FILE", apply_method = "immediate" }, # needed to export slowquery logs
  ]
  parameters = merge(
    { for p in local.default_parameters : p.name => p },
    { for p in var.parameters : p.name => p },
  )
}

# ---------------------------------------------------------------------------
# Subnet group and parameter group
# ---------------------------------------------------------------------------
resource "aws_db_subnet_group" "this" {
  name        = local.identifier
  description = "Subnets of ${local.identifier}"
  subnet_ids  = var.subnet_ids

  tags = {
    Name = local.identifier
  }
}

resource "aws_db_parameter_group" "this" {
  # name_prefix + create_before_destroy lets an engine major upgrade swap the family.
  name_prefix = "${local.identifier}-"
  family      = local.family
  description = "Parameters of ${local.identifier}"

  dynamic "parameter" {
    for_each = local.parameters

    content {
      name         = parameter.value.name
      value        = parameter.value.value
      apply_method = parameter.value.apply_method
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# Log groups, created first so RDS does not create them without retention
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "this" {
  #checkov:skip=CKV_AWS_338:1-year retention is a cost decision; log_retention_days sets it (14 days by default).
  #checkov:skip=CKV_AWS_158:CloudWatch Logs encrypts with an AWS-owned key by default.
  for_each = toset(local.logs_exports)

  name              = "/aws/rds/instance/${local.identifier}/${each.value}"
  retention_in_days = var.log_retention_days
}

# ---------------------------------------------------------------------------
# DB instance
# ---------------------------------------------------------------------------
resource "aws_db_instance" "this" {
  #checkov:skip=CKV_AWS_157:Multi-AZ doubles the cost; multi_az turns it on.
  #checkov:skip=CKV_AWS_293:Deletion protection blocks lab cleanup; deletion_protection turns it on.
  #checkov:skip=CKV_AWS_353:Performance Insights is opt-in (MySQL on db.t4g.micro does not support it); enable_performance_insights turns it on.
  #checkov:skip=CKV_AWS_354:Performance Insights is off by default; when on it uses kms_key_arn or the aws/rds key.
  #checkov:skip=CKV_AWS_118:Enhanced Monitoring is billed through CloudWatch Logs; monitoring_interval turns it on.
  identifier     = local.identifier
  engine         = var.engine
  engine_version = local.engine_version
  instance_class = var.instance_class
  port           = local.port

  db_name                       = var.db_name
  username                      = var.username
  manage_master_user_password   = true # password generated and stored in Secrets Manager by RDS
  master_user_secret_kms_key_id = var.master_user_secret_kms_key_arn

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = true
  kms_key_id            = var.kms_key_arn

  db_subnet_group_name                = aws_db_subnet_group.this.name
  vpc_security_group_ids              = var.security_group_ids
  publicly_accessible                 = false
  parameter_group_name                = aws_db_parameter_group.this.name
  iam_database_authentication_enabled = true
  ca_cert_identifier                  = "rds-ca-rsa2048-g1"

  multi_az                = var.multi_az
  backup_retention_period = var.backup_retention_period
  backup_window           = var.backup_window
  maintenance_window      = var.maintenance_window
  copy_tags_to_snapshot   = true
  deletion_protection     = var.deletion_protection
  skip_final_snapshot     = var.skip_final_snapshot
  # Timestamped so repeated destroy/create cycles do not collide.
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${local.identifier}-final-${formatdate("YYYYMMDDhhmmss", timestamp())}"

  auto_minor_version_upgrade  = true
  allow_major_version_upgrade = false
  apply_immediately           = var.apply_immediately

  enabled_cloudwatch_logs_exports       = local.logs_exports
  performance_insights_enabled          = var.enable_performance_insights
  performance_insights_retention_period = var.enable_performance_insights ? var.performance_insights_retention_period : null
  performance_insights_kms_key_id       = var.enable_performance_insights ? var.kms_key_arn : null
  monitoring_interval                   = var.monitoring_interval
  monitoring_role_arn                   = var.monitoring_interval > 0 ? aws_iam_role.monitoring[0].arn : null

  tags = {
    Name = local.identifier
  }

  lifecycle {
    # timestamp() changes on every plan; the identifier only matters at destroy time.
    ignore_changes = [final_snapshot_identifier]
  }

  depends_on = [aws_cloudwatch_log_group.this]
}
