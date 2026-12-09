output "instance_id" {
  description = "EC2 instance ID. Input instance_id for storage/ebs; target for an ALB/NLB target group."
  value       = aws_instance.this.id
}

output "instance_arn" {
  description = "EC2 instance ARN."
  value       = aws_instance.this.arn
}

output "ami_id" {
  description = "AMI the instance was launched from."
  value       = aws_instance.this.ami
}

output "availability_zone" {
  description = "Availability Zone of the instance."
  value       = aws_instance.this.availability_zone
}

output "private_ip" {
  description = "Private IPv4 address."
  value       = aws_instance.this.private_ip
}

output "public_ip" {
  description = "Public IPv4 address: the Elastic IP when enabled, otherwise the auto-assigned one (null in a private subnet)."
  value       = try(aws_eip.this[0].public_ip, aws_instance.this.public_ip != "" ? aws_instance.this.public_ip : null)
}

output "iam_role_name" {
  description = "Instance role created by this folder (null when iam_instance_profile_name is passed in)."
  value       = try(aws_iam_role.this[0].name, null)
}

output "instance_profile_name" {
  description = "Instance profile attached to the instance."
  value       = local.instance_profile_name
}

output "key_name" {
  description = "Key pair name (null when public_key_path is not set)."
  value       = try(aws_key_pair.this[0].key_name, null)
}

output "ssm_start_session_command" {
  description = "Open a shell on the instance through SSM Session Manager (needs the Session Manager plugin for the AWS CLI)."
  value       = "aws ssm start-session --target ${aws_instance.this.id} --region ${var.region}"
}
