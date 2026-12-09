# ---------------------------------------------------------------------------
# Scheduled snapshots with Amazon Data Lifecycle Manager
# ---------------------------------------------------------------------------
data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

data "aws_iam_policy_document" "dlm_assume" {
  count = var.enable_snapshots ? 1 : 0

  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["dlm.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "dlm" {
  count = var.enable_snapshots ? 1 : 0

  name               = "${local.volume_name}-dlm"
  description        = "Lets Data Lifecycle Manager create and delete snapshots of ${local.volume_name}."
  assume_role_policy = data.aws_iam_policy_document.dlm_assume[0].json
}

# AWS-managed policy scoped to what DLM needs for EBS snapshots.
resource "aws_iam_role_policy_attachment" "dlm" {
  count = var.enable_snapshots ? 1 : 0

  role       = aws_iam_role.dlm[0].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSDataLifecycleManagerServiceRole"
}

resource "aws_dlm_lifecycle_policy" "this" {
  count = var.enable_snapshots ? 1 : 0

  description        = "Snapshots of ${local.volume_name} every ${var.snapshot_interval_hours}h, keep ${var.snapshot_retain_count}"
  execution_role_arn = aws_iam_role.dlm[0].arn
  state              = "ENABLED"

  policy_details {
    resource_types = ["VOLUME"]

    target_tags = {
      SnapshotPolicy = local.volume_name
    }

    schedule {
      name      = "every-${var.snapshot_interval_hours}h"
      copy_tags = true

      create_rule {
        interval      = var.snapshot_interval_hours
        interval_unit = "HOURS"
        times         = [var.snapshot_time]
      }

      retain_rule {
        count = var.snapshot_retain_count
      }

      tags_to_add = {
        SnapshotCreator = "DLM"
      }
    }
  }

  tags = {
    Name = "${local.volume_name}-snapshots"
  }

  depends_on = [aws_iam_role_policy_attachment.dlm]
}
