output "alb_arn" {
  description = "ALB ARN (for WAF association in security/waf)."
  value       = aws_lb.this.arn
}

output "alb_arn_suffix" {
  description = "ALB ARN suffix, the LoadBalancer dimension of CloudWatch metrics."
  value       = aws_lb.this.arn_suffix
}

output "alb_dns_name" {
  description = "DNS name of the ALB. Input alias target for networking/route53."
  value       = aws_lb.this.dns_name
}

output "alb_zone_id" {
  description = "Hosted zone ID of the ALB, for Route 53 alias records."
  value       = aws_lb.this.zone_id
}

output "url" {
  description = "Base URL of the load balancer."
  value       = "${local.https ? "https" : "http"}://${aws_lb.this.dns_name}"
}

output "target_group_arn" {
  description = "Target group ARN. Input target_group_arns for compute/asg, target_group_arn for compute/ecs."
  value       = aws_lb_target_group.this.arn
}

output "target_group_arn_suffix" {
  description = "Target group ARN suffix, the TargetGroup dimension of CloudWatch metrics."
  value       = aws_lb_target_group.this.arn_suffix
}

output "target_group_name" {
  description = "Target group name."
  value       = aws_lb_target_group.this.name
}

output "http_listener_arn" {
  description = "HTTP (port 80) listener ARN."
  value       = aws_lb_listener.http.arn
}

output "https_listener_arn" {
  description = "HTTPS (port 443) listener ARN (null without certificate_arn). For CodeDeploy ECS blue/green."
  value       = try(aws_lb_listener.https[0].arn, null)
}

output "access_logs_bucket" {
  description = "S3 bucket receiving access logs (null when disabled)."
  value       = try(aws_s3_bucket.logs[0].id, null)
}
