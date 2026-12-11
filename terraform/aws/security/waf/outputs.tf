output "web_acl_arn" {
  description = "Web ACL ARN. For CLOUDFRONT scope: input web_acl_arn of networking/cloudfront."
  value       = aws_wafv2_web_acl.this.arn
}

output "web_acl_id" {
  description = "Web ACL ID."
  value       = aws_wafv2_web_acl.this.id
}

output "web_acl_name" {
  description = "Web ACL name."
  value       = aws_wafv2_web_acl.this.name
}

output "web_acl_capacity" {
  description = "Web ACL capacity units (WCU) in use; 1,500 are included in the base price."
  value       = aws_wafv2_web_acl.this.capacity
}

output "log_group_name" {
  description = "CloudWatch log group with WAF logs (null when logging is off)."
  value       = one(aws_cloudwatch_log_group.waf[*].name)
}

output "associated_resource_arns" {
  description = "Resources this ACL is associated with."
  value       = keys(aws_wafv2_web_acl_association.this)
}

output "blocked_ip_set_arn" {
  description = "ARN of the blocked IP set (null when blocked_ip_cidrs is empty)."
  value       = one(aws_wafv2_ip_set.blocked[*].arn)
}
