locals {
  name_prefix = "${var.project}-${var.environment}"
  fs_name     = "${local.name_prefix}-${var.name}"

  # EFS takes one transition per lifecycle_policy block.
  lifecycle_transitions = {
    for k, v in {
      transition_to_ia                    = var.transition_to_ia
      transition_to_archive               = var.transition_to_archive
      transition_to_primary_storage_class = var.transition_to_primary_storage_class
    } : k => v if v != null
  }
}

# ---------------------------------------------------------------------------
# File system
# ---------------------------------------------------------------------------
resource "aws_efs_file_system" "this" {
  #checkov:skip=CKV_AWS_184:Encrypted with the AWS-managed aws/elasticfilesystem key by default; kms_key_arn switches to a customer-managed key.
  creation_token                  = local.fs_name
  encrypted                       = true
  kms_key_id                      = var.kms_key_arn
  performance_mode                = var.performance_mode
  throughput_mode                 = var.throughput_mode
  provisioned_throughput_in_mibps = var.throughput_mode == "provisioned" ? var.provisioned_throughput_in_mibps : null

  dynamic "lifecycle_policy" {
    for_each = local.lifecycle_transitions

    content {
      transition_to_ia                    = lifecycle_policy.key == "transition_to_ia" ? lifecycle_policy.value : null
      transition_to_archive               = lifecycle_policy.key == "transition_to_archive" ? lifecycle_policy.value : null
      transition_to_primary_storage_class = lifecycle_policy.key == "transition_to_primary_storage_class" ? lifecycle_policy.value : null
    }
  }

  tags = {
    Name = local.fs_name
  }
}

# Automatic backups cost per GB, so they are a toggle (enable_backup); turn them on for production.
resource "aws_efs_backup_policy" "this" {
  file_system_id = aws_efs_file_system.this.id

  backup_policy {
    status = var.enable_backup ? "ENABLED" : "DISABLED"
  }
}

# ---------------------------------------------------------------------------
# Mount targets: one per subnet (AZ)
# ---------------------------------------------------------------------------
resource "aws_efs_mount_target" "this" {
  for_each = toset(var.subnet_ids)

  file_system_id  = aws_efs_file_system.this.id
  subnet_id       = each.value
  security_groups = var.security_group_ids
}

# ---------------------------------------------------------------------------
# Access points
# ---------------------------------------------------------------------------
resource "aws_efs_access_point" "this" {
  for_each = var.access_points

  file_system_id = aws_efs_file_system.this.id

  posix_user {
    uid            = each.value.posix_uid
    gid            = each.value.posix_gid
    secondary_gids = each.value.secondary_gids
  }

  root_directory {
    path = each.value.path

    # Created on first use with this owner, so clients never need root.
    creation_info {
      owner_uid   = each.value.posix_uid
      owner_gid   = each.value.posix_gid
      permissions = each.value.permissions
    }
  }

  tags = {
    Name = "${local.fs_name}-${each.key}"
  }
}

# ---------------------------------------------------------------------------
# File system policy: mount only through a mount target, TLS required
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "fs" {
  statement {
    sid = "AllowMountViaMountTarget"
    actions = concat(
      ["elasticfilesystem:ClientMount", "elasticfilesystem:ClientWrite"],
      var.allow_root_access ? ["elasticfilesystem:ClientRootAccess"] : [],
    )
    resources = [aws_efs_file_system.this.arn]

    # Network access is still limited by the mount target security groups.
    principals {
      type        = "AWS"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "elasticfilesystem:AccessedViaMountTarget"
      values   = ["true"]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["*"]
    resources = [aws_efs_file_system.this.arn]

    principals {
      type        = "AWS"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_efs_file_system_policy" "this" {
  file_system_id = aws_efs_file_system.this.id
  policy         = data.aws_iam_policy_document.fs.json
}
