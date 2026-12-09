# ---------------------------------------------------------------------------
# Launch template: encrypted gp3 root volume and IMDSv2 for every node.
# Instance types and AMI stay on the node group so EKS manages AMI updates.
# ---------------------------------------------------------------------------
resource "aws_launch_template" "node" {
  #checkov:skip=CKV_AWS_341:Hop limit 2 is the EKS default so pods without Pod Identity still work; set node_metadata_hop_limit = 1 to block pod access to IMDS.
  name                   = "${local.cluster_name}-node"
  description            = "Managed node group nodes of ${local.cluster_name}."
  update_default_version = true

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = var.node_metadata_hop_limit
  }

  block_device_mappings {
    device_name = startswith(var.node_ami_type, "BOTTLEROCKET") ? "/dev/xvdb" : "/dev/xvda"

    ebs {
      volume_type           = "gp3"
      volume_size           = var.node_disk_size
      encrypted             = true
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "${local.cluster_name}-node"
    }
  }

  tags = {
    Name = "${local.cluster_name}-node"
  }
}

resource "aws_eks_node_group" "default" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = "${local.cluster_name}-default"
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = var.subnet_ids
  version         = aws_eks_cluster.this.version
  ami_type        = var.node_ami_type
  capacity_type   = var.node_capacity_type
  instance_types  = var.node_instance_types
  labels          = var.node_labels

  scaling_config {
    min_size     = var.node_min_size
    desired_size = var.node_desired_size
    max_size     = var.node_max_size
  }

  update_config {
    max_unavailable = 1
  }

  launch_template {
    id      = aws_launch_template.node.id
    version = aws_launch_template.node.latest_version
  }

  lifecycle {
    # A cluster autoscaler or Karpenter changes the desired size; keep its value.
    ignore_changes = [scaling_config[0].desired_size]
  }

  # Nodes need the CNI and kube-proxy to become Ready, and the role policies to join.
  depends_on = [
    aws_iam_role_policy_attachment.node,
    aws_eks_addon.before_nodes,
  ]
}
