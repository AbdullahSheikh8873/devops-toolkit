output "trail_arn" {
  description = "Trail ARN."
  value       = aws_cloudtrail.this.arn
}

output "trail_name" {
  description = "Trail name."
  value       = aws_cloudtrail.this.name
}

output "bucket_name" {
  description = "S3 bucket with the log files (AWSLogs/<account>/CloudTrail/<region>/...)."
  value       = aws_s3_bucket.logs.id
}

output "bucket_arn" {
  description = "S3 bucket ARN."
  value       = aws_s3_bucket.logs.arn
}

output "cloudwatch_log_group_name" {
  description = "CloudWatch log group receiving the events (null when disabled). Input for metric filters in monitoring/cloudwatch."
  value       = one(aws_cloudwatch_log_group.trail[*].name)
}

output "cloudwatch_log_group_arn" {
  description = "CloudWatch log group ARN (null when disabled)."
  value       = one(aws_cloudwatch_log_group.trail[*].arn)
}

output "validate_logs_command" {
  description = "AWS CLI command that verifies log file integrity for the last 24 hours."
  value       = "aws cloudtrail validate-logs --trail-arn ${aws_cloudtrail.this.arn} --start-time $(date -u -d '-1 day' +%Y-%m-%dT%H:%M:%SZ)"
}
