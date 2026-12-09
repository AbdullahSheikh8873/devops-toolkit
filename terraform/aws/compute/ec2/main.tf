data "aws_partition" "current" {}

# The AMI architecture must match the instance type (t4g.* = arm64).
data "aws_ec2_instance_type" "this" {
  instance_type = var.instance_type
}

locals {
  name_prefix = "${var.project}-${var.environment}"
  name        = "${local.name_prefix}-${var.name}"

  architecture = contains(data.aws_ec2_instance_type.this.supported_architectures, "x86_64") ? "x86_64" : "arm64"

  # Public SSM parameters always point at the latest image of each OS.
  ami_ssm_parameters = {
    "ubuntu-24.04" = "/aws/service/canonical/ubuntu/server/24.04/stable/current/${local.architecture == "arm64" ? "arm64" : "amd64"}/hvm/ebs-gp3/ami-id"
    "al2023"       = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-${local.architecture}"
  }

  ami_id = coalesce(var.ami_id, try(data.aws_ssm_parameter.ami[0].insecure_value, null))

  user_data = var.user_data != null ? var.user_data : (
    var.enable_nginx_demo ? templatefile("${path.module}/templates/user-data.sh.tftpl", { name = local.name }) : null
  )

  burstable = startswith(var.instance_type, "t")
}

data "aws_ssm_parameter" "ami" {
  count = var.ami_id == null ? 1 : 0

  name = local.ami_ssm_parameters[var.os]
}

# ---------------------------------------------------------------------------
# Optional SSH key pair (SSM Session Manager is the preferred way in)
# ---------------------------------------------------------------------------
resource "aws_key_pair" "this" {
  count = var.public_key_path == null ? 0 : 1

  key_name   = "${local.name}-key"
  public_key = file(pathexpand(var.public_key_path))
}

# ---------------------------------------------------------------------------
# Instance
# ---------------------------------------------------------------------------
resource "aws_instance" "this" {
  #checkov:skip=CKV_AWS_126:Detailed monitoring costs extra; enable_detailed_monitoring turns it on.
  #checkov:skip=CKV_AWS_135:Current-generation types are EBS-optimized by default, and forcing it fails on older types such as t2.
  ami                         = local.ami_id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = var.security_group_ids
  associate_public_ip_address = var.associate_public_ip_address
  iam_instance_profile        = local.instance_profile_name
  key_name                    = try(aws_key_pair.this[0].key_name, null)
  monitoring                  = var.enable_detailed_monitoring
  disable_api_termination     = var.disable_api_termination
  user_data                   = local.user_data
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "disabled"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_size
    encrypted             = true
    kms_key_id            = var.kms_key_arn
    delete_on_termination = true

    tags = {
      Name = "${local.name}-root"
    }
  }

  dynamic "credit_specification" {
    for_each = local.burstable ? [1] : []

    content {
      cpu_credits = var.cpu_credits
    }
  }

  tags = {
    Name = local.name
  }

  lifecycle {
    # A newer AMI in the SSM parameter must not replace a running instance on the next apply.
    # Roll it deliberately: terraform apply -replace=aws_instance.this
    ignore_changes = [ami]
  }
}

# ---------------------------------------------------------------------------
# Optional Elastic IP
# ---------------------------------------------------------------------------
resource "aws_eip" "this" {
  count = var.enable_elastic_ip ? 1 : 0

  domain   = "vpc"
  instance = aws_instance.this.id

  tags = {
    Name = "${local.name}-eip"
  }
}
