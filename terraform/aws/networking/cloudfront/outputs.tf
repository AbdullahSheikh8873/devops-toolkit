output "distribution_id" {
  description = "CloudFront distribution ID (for cache invalidations)."
  value       = aws_cloudfront_distribution.this.id
}

output "distribution_arn" {
  description = "CloudFront distribution ARN."
  value       = aws_cloudfront_distribution.this.arn
}

output "distribution_domain_name" {
  description = "*.cloudfront.net domain name. Alias target for networking/route53 (zone ID Z2FDTNDATAQYW2)."
  value       = aws_cloudfront_distribution.this.domain_name
}

output "distribution_hosted_zone_id" {
  description = "Route 53 hosted zone ID for alias records to the distribution."
  value       = aws_cloudfront_distribution.this.hosted_zone_id
}

output "url" {
  description = "HTTPS URL of the site (first alias if set, otherwise the cloudfront.net domain)."
  value       = "https://${length(var.aliases) > 0 ? var.aliases[0] : aws_cloudfront_distribution.this.domain_name}"
}

output "bucket_name" {
  description = "Private origin bucket: upload the site here."
  value       = aws_s3_bucket.site.id
}

output "bucket_arn" {
  description = "Origin bucket ARN."
  value       = aws_s3_bucket.site.arn
}

output "deploy_commands" {
  description = "Upload a local ./dist folder and invalidate the cache."
  value       = "aws s3 sync ./dist s3://${aws_s3_bucket.site.id} --delete && aws cloudfront create-invalidation --distribution-id ${aws_cloudfront_distribution.this.id} --paths '/*'"
}
