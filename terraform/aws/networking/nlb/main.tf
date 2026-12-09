locals {
  name_prefix = "${var.project}-${var.environment}"
  # Load balancer and target group names are limited to 32 characters.
  nlb_name = "${trimsuffix(substr(local.name_prefix, 0, 28), "-")}-nlb"
  tg_name  = "${trimsuffix(substr(local.name_prefix, 0, 25), "-")}-nlb-tg"
}

# ---------------------------------------------------------------------------
# Network Load Balancer
# ---------------------------------------------------------------------------
resource "aws_lb" "this" {
  #checkov:skip=CKV_AWS_91:NLB access logs exist only for TLS listeners and need an S3 bucket; out of scope for the TCP default.
  #checkov:skip=CKV_AWS_150:Deletion protection blocks lab cleanup; enable_deletion_protection turns it on.
  #checkov:skip=CKV_AWS_152:Cross-zone traffic is billed as inter-AZ data transfer on NLBs; enable_cross_zone_load_balancing turns it on.
  #checkov:skip=CKV2_AWS_20:Not applicable: a Network Load Balancer has no HTTP listener to redirect (layer 4).
  name                             = local.nlb_name
  load_balancer_type               = "network"
  internal                         = var.internal
  subnets                          = var.subnet_ids
  security_groups                  = length(var.security_group_ids) > 0 ? var.security_group_ids : null
  enable_cross_zone_load_balancing = var.enable_cross_zone_load_balancing
  enable_deletion_protection       = var.enable_deletion_protection

  tags = {
    Name = local.nlb_name
  }
}

# ---------------------------------------------------------------------------
# Target group
# ---------------------------------------------------------------------------
resource "aws_lb_target_group" "this" {
  name                 = local.tg_name
  vpc_id               = var.vpc_id
  target_type          = var.target_type
  port                 = var.target_port
  protocol             = var.target_protocol
  deregistration_delay = var.deregistration_delay
  preserve_client_ip   = var.target_type == "alb" ? null : var.preserve_client_ip
  proxy_protocol_v2    = var.proxy_protocol_v2

  health_check {
    enabled             = true
    protocol            = var.health_check.protocol
    port                = var.health_check.port
    path                = var.health_check.protocol == "TCP" ? null : var.health_check.path
    interval            = var.health_check.interval
    healthy_threshold   = var.health_check.healthy_threshold
    unhealthy_threshold = var.health_check.unhealthy_threshold
  }

  tags = {
    Name = local.tg_name
  }
}

# ---------------------------------------------------------------------------
# Listener
# ---------------------------------------------------------------------------
resource "aws_lb_listener" "this" {
  #checkov:skip=CKV_AWS_2:NLB listeners are TCP pass-through by default (TLS ends at the target); listener_protocol = "TLS" terminates TLS here.
  load_balancer_arn = aws_lb.this.arn
  port              = var.listener_port
  protocol          = var.listener_protocol
  certificate_arn   = var.listener_protocol == "TLS" ? var.certificate_arn : null
  ssl_policy        = var.listener_protocol == "TLS" ? var.ssl_policy : null

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}
