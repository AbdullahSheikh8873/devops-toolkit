output "bucket_name" {
  description = "Bucket name."
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "Bucket ARN, for IAM policies (add /* for objects)."
  value       = aws_s3_bucket.this.arn
}

output "bucket_regional_domain_name" {
  description = "Regional domain name of the bucket (S3 REST endpoint over HTTPS)."
  value       = aws_s3_bucket.this.bucket_regional_domain_name
}

output "sse_algorithm" {
  description = "Default server-side encryption of the bucket."
  value       = var.sse_algorithm
}

output "website_endpoint" {
  description = "Static website endpoint (HTTP), or null when enable_website = false."
  value       = var.enable_website ? "http://${aws_s3_bucket_website_configuration.this[0].website_endpoint}" : null
}
