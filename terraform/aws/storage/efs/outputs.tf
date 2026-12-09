output "file_system_id" {
  description = "EFS file system ID (fs-...). Input for ECS / EKS volumes."
  value       = aws_efs_file_system.this.id
}

output "file_system_arn" {
  description = "EFS file system ARN, for IAM policies."
  value       = aws_efs_file_system.this.arn
}

output "dns_name" {
  description = "DNS name of the file system (resolves to the mount target in the client's AZ)."
  value       = aws_efs_file_system.this.dns_name
}

output "mount_target_ids" {
  description = "Mount target IDs by subnet ID."
  value       = { for subnet, mt in aws_efs_mount_target.this : subnet => mt.id }
}

output "access_point_ids" {
  description = "Access point IDs (fsap-...) by access point key."
  value       = { for k, ap in aws_efs_access_point.this : k => ap.id }
}

output "access_point_arns" {
  description = "Access point ARNs by access point key, for IAM conditions."
  value       = { for k, ap in aws_efs_access_point.this : k => ap.arn }
}

output "mount_commands" {
  description = "Mount command (amazon-efs-utils, TLS) per access point."
  value = {
    for k, ap in aws_efs_access_point.this :
    k => "sudo mount -t efs -o tls,accesspoint=${ap.id} ${aws_efs_file_system.this.id}:/ /mnt/efs/${k}"
  }
}
