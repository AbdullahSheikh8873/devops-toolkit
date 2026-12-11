output "pipeline_name" {
  description = "Pipeline name."
  value       = aws_codepipeline.this.name
}

output "pipeline_arn" {
  description = "Pipeline ARN."
  value       = aws_codepipeline.this.arn
}

output "pipeline_url" {
  description = "Console URL of the pipeline."
  value       = "https://${var.region}.console.aws.amazon.com/codesuite/codepipeline/pipelines/${aws_codepipeline.this.name}/view?region=${var.region}"
}

output "connection_arn" {
  description = "GitHub connection ARN (also usable as github_connection_arn in cicd/codebuild)."
  value       = local.connection_arn
}

output "connection_status" {
  description = "Status of the connection created here: PENDING until approved in the console, then AVAILABLE (null when reusing connection_arn)."
  value       = one(aws_codestarconnections_connection.github[*].connection_status)
}

output "artifact_bucket_name" {
  description = "Artifact bucket name. EC2 instances deployed with CodeDeploy need s3:GetObject on it."
  value       = aws_s3_bucket.artifacts.bucket
}

output "artifact_bucket_arn" {
  description = "Artifact bucket ARN."
  value       = aws_s3_bucket.artifacts.arn
}

output "pipeline_role_arn" {
  description = "Pipeline service role ARN."
  value       = aws_iam_role.pipeline.arn
}
