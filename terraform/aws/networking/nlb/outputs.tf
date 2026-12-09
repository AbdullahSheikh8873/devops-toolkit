output "nlb_arn" {
  description = "NLB ARN."
  value       = aws_lb.this.arn
}

output "nlb_arn_suffix" {
  description = "NLB ARN suffix, the LoadBalancer dimension of CloudWatch metrics."
  value       = aws_lb.this.arn_suffix
}

output "nlb_dns_name" {
  description = "DNS name of the NLB. Input alias target for networking/route53."
  value       = aws_lb.this.dns_name
}

output "nlb_zone_id" {
  description = "Hosted zone ID of the NLB, for Route 53 alias records."
  value       = aws_lb.this.zone_id
}

output "target_group_arn" {
  description = "Target group ARN. Input target_group_arns for compute/asg."
  value       = aws_lb_target_group.this.arn
}

output "target_group_name" {
  description = "Target group name."
  value       = aws_lb_target_group.this.name
}

output "listener_arn" {
  description = "Listener ARN."
  value       = aws_lb_listener.this.arn
}

output "endpoint" {
  description = "host:port clients connect to."
  value       = "${aws_lb.this.dns_name}:${var.listener_port}"
}
