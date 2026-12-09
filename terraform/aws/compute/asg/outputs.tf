output "autoscaling_group_name" {
  description = "Auto Scaling group name (for CodeDeploy deployment groups and CloudWatch alarms)."
  value       = aws_autoscaling_group.this.name
}

output "autoscaling_group_arn" {
  description = "Auto Scaling group ARN."
  value       = aws_autoscaling_group.this.arn
}

output "launch_template_id" {
  description = "Launch template ID."
  value       = aws_launch_template.this.id
}

output "launch_template_latest_version" {
  description = "Latest launch template version (the one the group uses)."
  value       = aws_launch_template.this.latest_version
}

output "ami_id" {
  description = "AMI in the launch template."
  value       = local.ami_id
}

output "iam_role_name" {
  description = "Instance role created by this folder (null when iam_instance_profile_name is passed in)."
  value       = try(aws_iam_role.this[0].name, null)
}

output "instance_profile_name" {
  description = "Instance profile used by the instances."
  value       = local.instance_profile_name
}

output "scaling_policy_arn" {
  description = "ARN of the CPU target tracking scaling policy."
  value       = aws_autoscaling_policy.cpu.arn
}
