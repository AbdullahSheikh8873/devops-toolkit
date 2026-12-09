# ---------------------------------------------------------------------------
# Instance role + profile (only when no existing profile is passed in).
# SSM Session Manager replaces SSH: no open port 22 and no key pair needed.
# ---------------------------------------------------------------------------
locals {
  create_instance_profile = var.iam_instance_profile_name == null
  instance_profile_name   = local.create_instance_profile ? aws_iam_instance_profile.this[0].name : var.iam_instance_profile_name

  role_policy_arns = local.create_instance_profile ? merge(
    { ssm = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore" },
    { for arn in var.additional_policy_arns : arn => arn },
  ) : {}
}

data "aws_iam_policy_document" "assume" {
  statement {
    sid     = "EC2AssumeRole"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  count = local.create_instance_profile ? 1 : 0

  name               = "${local.name}-role"
  description        = "Instance role for the ${local.name} Auto Scaling group: SSM Session Manager plus additional_policy_arns."
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

resource "aws_iam_role_policy_attachment" "this" {
  for_each = local.role_policy_arns

  role       = aws_iam_role.this[0].name
  policy_arn = each.value
}

resource "aws_iam_instance_profile" "this" {
  count = local.create_instance_profile ? 1 : 0

  name = "${local.name}-profile"
  role = aws_iam_role.this[0].name
}
