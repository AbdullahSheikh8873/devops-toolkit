output "project_name" {
  description = "CodeBuild project name. Input codebuild_project_name for cicd/codepipeline."
  value       = aws_codebuild_project.this.name
}

output "project_arn" {
  description = "CodeBuild project ARN."
  value       = aws_codebuild_project.this.arn
}

output "service_role_name" {
  description = "Build role name. Input codebuild_service_role_name for cicd/codepipeline (grants it the pipeline artifact bucket)."
  value       = aws_iam_role.this.name
}

output "service_role_arn" {
  description = "Build role ARN."
  value       = aws_iam_role.this.arn
}

output "log_group_name" {
  description = "CloudWatch log group with the build logs."
  value       = aws_cloudwatch_log_group.this.name
}

output "cache_bucket_name" {
  description = "S3 cache bucket (null when enable_s3_cache = false)."
  value       = one(aws_s3_bucket.cache[*].bucket)
}

output "start_build_command" {
  description = "AWS CLI command that starts a build (GITHUB source; CODEPIPELINE builds are started by the pipeline)."
  value       = "aws codebuild start-build --project-name ${aws_codebuild_project.this.name} --region ${var.region}"
}
