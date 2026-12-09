locals {
  name_prefix = "${var.project}-${var.environment}"
  # Load balancer names are limited to 32 characters.
  alb_name = "${trimsuffix(substr(local.name_prefix, 0, 28), "-")}-alb"
  https    = var.certificate_arn != null

  # Extra rules go on the listener that actually serves traffic.
  main_listener_arn = local.https ? aws_lb_listener.https[0].arn : aws_lb_listener.http.arn
}

# ---------------------------------------------------------------------------
# Application Load Balancer
# ---------------------------------------------------------------------------
resource "aws_lb" "this" {
  #checkov:skip=CKV_AWS_91:Access logs need an S3 bucket and cost storage; enable_access_logs creates one.
  #checkov:skip=CKV_AWS_150:Deletion protection blocks lab cleanup; enable_deletion_protection turns it on.
  #checkov:skip=CKV2_AWS_28:WAF is attached from terraform/aws/security/waf (Phase 4); its cost is opt-in.
  name                       = local.alb_name
  load_balancer_type         = "application"
  internal                   = var.internal
  security_groups            = var.security_group_ids
  subnets                    = var.subnet_ids
  idle_timeout               = var.idle_timeout
  enable_deletion_protection = var.enable_deletion_protection
  enable_http2               = true
  drop_invalid_header_fields = true # blocks HTTP request smuggling via malformed headers
  desync_mitigation_mode     = "defensive"

  dynamic "access_logs" {
    for_each = var.enable_access_logs ? [1] : []

    content {
      bucket  = aws_s3_bucket.logs[0].id
      prefix  = "alb"
      enabled = true
    }
  }

  tags = {
    Name = local.alb_name
  }

  # The bucket policy must exist before the ALB validates log delivery.
  depends_on = [aws_s3_bucket_policy.logs]
}

# ---------------------------------------------------------------------------
# Target group
# ---------------------------------------------------------------------------
resource "aws_lb_target_group" "this" {
  #checkov:skip=CKV_AWS_378:TLS ends at the ALB and traffic to targets stays inside the VPC; target_protocol = "HTTPS" encrypts it end to end.
  name                 = "${local.name_prefix}-tg"
  vpc_id               = var.vpc_id
  target_type          = var.target_type
  port                 = var.target_port
  protocol             = var.target_protocol
  deregistration_delay = var.deregistration_delay

  health_check {
    enabled             = true
    protocol            = var.target_protocol
    port                = "traffic-port"
    path                = var.health_check.path
    matcher             = var.health_check.matcher
    interval            = var.health_check.interval
    timeout             = var.health_check.timeout
    healthy_threshold   = var.health_check.healthy_threshold
    unhealthy_threshold = var.health_check.unhealthy_threshold
  }

  tags = {
    Name = "${local.name_prefix}-tg"
  }
}

# ---------------------------------------------------------------------------
# Listeners: HTTP forwards (no certificate) or redirects to HTTPS (certificate set)
# ---------------------------------------------------------------------------
resource "aws_lb_listener" "http" {
  #checkov:skip=CKV_AWS_2:HTTP forwards only while no certificate_arn is set; with a certificate it redirects to HTTPS.
  #checkov:skip=CKV_AWS_103:TLS policy applies to the HTTPS listener; this one is plain HTTP or a redirect.
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = local.https ? "redirect" : "forward"
    target_group_arn = local.https ? null : aws_lb_target_group.this.arn

    dynamic "redirect" {
      for_each = local.https ? [1] : []

      content {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
  }
}

resource "aws_lb_listener" "https" {
  count = local.https ? 1 : 0

  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = var.ssl_policy
  certificate_arn   = var.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}

resource "aws_lb_listener_certificate" "additional" {
  for_each = local.https ? toset(var.additional_certificate_arns) : toset([])

  listener_arn    = aws_lb_listener.https[0].arn
  certificate_arn = each.value
}

# ---------------------------------------------------------------------------
# Listener rules example
# ---------------------------------------------------------------------------
resource "aws_lb_listener_rule" "this" {
  for_each = var.listener_rules

  listener_arn = local.main_listener_arn
  priority     = each.value.priority

  dynamic "condition" {
    for_each = length(each.value.path_patterns) > 0 ? [1] : []

    content {
      path_pattern {
        values = each.value.path_patterns
      }
    }
  }

  dynamic "condition" {
    for_each = length(each.value.host_headers) > 0 ? [1] : []

    content {
      host_header {
        values = each.value.host_headers
      }
    }
  }

  action {
    type             = each.value.fixed_response == null ? "forward" : "fixed-response"
    target_group_arn = each.value.fixed_response == null ? aws_lb_target_group.this.arn : null

    dynamic "fixed_response" {
      for_each = each.value.fixed_response == null ? [] : [each.value.fixed_response]

      content {
        status_code  = tostring(fixed_response.value.status_code)
        content_type = fixed_response.value.content_type
        message_body = fixed_response.value.message_body
      }
    }
  }

  tags = {
    Name = "${local.name_prefix}-rule-${each.key}"
  }
}
