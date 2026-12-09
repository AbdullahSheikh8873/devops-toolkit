# ---------------------------------------------------------------------------
# Reusable EC2 instance role + instance profile.
# SSM Session Manager replaces SSH: no open port 22 and no key pairs needed.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    sid     = "EC2AssumeRole"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

locals {
  ec2_role_policy_arns = var.create_ec2_instance_role ? merge(
    { ssm = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore" },
    var.ec2_role_attach_cloudwatch_agent ? { cloudwatch-agent = "arn:${local.partition}:iam::aws:policy/CloudWatchAgentServerPolicy" } : {},
    var.attach_example_policy_to_ec2_role && var.create_example_app_policy ? { example-app = aws_iam_policy.example_app[0].arn } : {},
    { for i, arn in var.ec2_role_additional_policy_arns : "additional-${i}" => arn },
  ) : {}
}

resource "aws_iam_role" "ec2" {
  count = var.create_ec2_instance_role ? 1 : 0

  name               = "${local.name_prefix}-ec2-instance-role"
  description        = "Default EC2 instance role: SSM Session Manager and optional CloudWatch agent."
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "ec2" {
  for_each = local.ec2_role_policy_arns

  role       = aws_iam_role.ec2[0].name
  policy_arn = each.value
}

resource "aws_iam_instance_profile" "ec2" {
  count = var.create_ec2_instance_role ? 1 : 0

  name = "${local.name_prefix}-ec2-instance-profile"
  role = aws_iam_role.ec2[0].name
}
