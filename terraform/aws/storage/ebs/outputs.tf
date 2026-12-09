output "volume_id" {
  description = "EBS volume ID."
  value       = aws_ebs_volume.this.id
}

output "volume_arn" {
  description = "EBS volume ARN."
  value       = aws_ebs_volume.this.arn
}

output "availability_zone" {
  description = "AZ of the volume (only instances in this AZ can attach it)."
  value       = aws_ebs_volume.this.availability_zone
}

output "attached_instance_id" {
  description = "Instance the volume is attached to (null when standalone)."
  value       = var.instance_id
}

output "device_name" {
  description = "Device name of the attachment (null when standalone)."
  value       = var.instance_id != null ? aws_volume_attachment.this[0].device_name : null
}

output "dlm_policy_id" {
  description = "Data Lifecycle Manager policy ID (null when enable_snapshots = false)."
  value       = var.enable_snapshots ? aws_dlm_lifecycle_policy.this[0].id : null
}
