locals {
  name_prefix = "${var.project}-${var.environment}"
  volume_name = "${local.name_prefix}-${var.name}"

  # The instance decides the AZ when the volume is attached.
  availability_zone = var.instance_id != null ? data.aws_instance.target[0].availability_zone : var.availability_zone
}

data "aws_instance" "target" {
  count = var.instance_id != null ? 1 : 0

  instance_id = var.instance_id
}

# ---------------------------------------------------------------------------
# gp3 volume, always encrypted
# ---------------------------------------------------------------------------
resource "aws_ebs_volume" "this" {
  #checkov:skip=CKV_AWS_189:Encrypted with the AWS-managed aws/ebs key by default; kms_key_arn switches to a customer-managed key.
  availability_zone = local.availability_zone
  type              = "gp3"
  size              = var.size
  iops              = var.iops
  throughput        = var.throughput
  encrypted         = true
  kms_key_id        = var.kms_key_arn
  final_snapshot    = var.final_snapshot

  tags = {
    Name = local.volume_name
    # Data Lifecycle Manager selects volumes by this tag.
    SnapshotPolicy = local.volume_name
  }
}

resource "aws_volume_attachment" "this" {
  count = var.instance_id != null ? 1 : 0

  device_name                    = var.device_name
  volume_id                      = aws_ebs_volume.this.id
  instance_id                    = var.instance_id
  stop_instance_before_detaching = var.stop_instance_before_detaching
}
