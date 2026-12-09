data "aws_partition" "current" {}

data "aws_caller_identity" "current" {}

locals {
  name_prefix  = "${var.project}-${var.environment}"
  cluster_name = "${local.name_prefix}-eks"
  partition    = data.aws_partition.current.partition
  account_id   = data.aws_caller_identity.current.account_id

  create_kms_key = var.kms_key_arn == null
  kms_key_arn    = local.create_kms_key ? aws_kms_key.eks[0].arn : var.kms_key_arn
}

# ---------------------------------------------------------------------------
# KMS key for envelope encryption of Kubernetes secrets
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "kms" {
  count = local.create_kms_key ? 1 : 0

  # Default key policy: the account (via IAM policies) administers and uses the key.
  statement {
    sid       = "EnableAccountIAMPolicies"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }
}

resource "aws_kms_key" "eks" {
  count = local.create_kms_key ? 1 : 0

  description             = "Encrypts Kubernetes secrets of the ${local.cluster_name} cluster"
  enable_key_rotation     = true
  deletion_window_in_days = var.kms_deletion_window_in_days
  policy                  = data.aws_iam_policy_document.kms[0].json
}

resource "aws_kms_alias" "eks" {
  count = local.create_kms_key ? 1 : 0

  name          = "alias/${local.cluster_name}"
  target_key_id = aws_kms_key.eks[0].key_id
}

# ---------------------------------------------------------------------------
# Control plane logs (created first so EKS does not create it without retention)
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "cluster" {
  #checkov:skip=CKV_AWS_338:1-year retention is a cost decision; log_retention_days sets it (14 days by default).
  #checkov:skip=CKV_AWS_158:CloudWatch Logs encrypts with an AWS-owned key by default.
  name              = "/aws/eks/${local.cluster_name}/cluster"
  retention_in_days = var.log_retention_days
}

# ---------------------------------------------------------------------------
# Cluster
# ---------------------------------------------------------------------------
resource "aws_eks_cluster" "this" {
  #checkov:skip=CKV_AWS_37:All five log types cost more; cluster_log_types enables api, controllerManager and scheduler too.
  #checkov:skip=CKV_AWS_39:The public endpoint is limited to endpoint_public_access_cidrs (required, 0.0.0.0/0 rejected); endpoint_public_access = false makes it private.
  name     = local.cluster_name
  role_arn = aws_iam_role.cluster.arn
  version  = var.kubernetes_version

  enabled_cluster_log_types = var.cluster_log_types
  deletion_protection       = var.deletion_protection

  # Core add-ons are installed as managed add-ons (addons.tf) instead of the unmanaged defaults.
  bootstrap_self_managed_addons = false

  vpc_config {
    subnet_ids              = var.subnet_ids
    security_group_ids      = var.additional_security_group_ids
    endpoint_private_access = true
    endpoint_public_access  = var.endpoint_public_access
    public_access_cidrs     = var.endpoint_public_access ? var.endpoint_public_access_cidrs : null
  }

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = var.bootstrap_cluster_creator_admin_permissions
  }

  encryption_config {
    resources = ["secrets"]

    provider {
      key_arn = local.kms_key_arn
    }
  }

  upgrade_policy {
    support_type = var.support_type
  }

  depends_on = [
    aws_iam_role_policy_attachment.cluster,
    aws_iam_role_policy.cluster_kms,
    aws_cloudwatch_log_group.cluster,
  ]
}

# ---------------------------------------------------------------------------
# IAM OIDC provider for IRSA (Pod Identity needs none)
# ---------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "eks" {
  count = var.enable_irsa ? 1 : 0

  url            = aws_eks_cluster.this.identity[0].oidc[0].issuer
  client_id_list = ["sts.amazonaws.com"]

  tags = {
    Name = "${local.cluster_name}-irsa"
  }
}
