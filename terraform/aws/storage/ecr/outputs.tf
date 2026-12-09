output "repository_urls" {
  description = "Repository URLs by name (<account>.dkr.ecr.<region>.amazonaws.com/<project>-<env>/<name>). Input ecr_repository_url for cicd/codebuild, container_image base for compute/ecs."
  value       = { for k, r in aws_ecr_repository.this : k => r.repository_url }
}

output "repository_arns" {
  description = "Repository ARNs by name, for IAM policies."
  value       = { for k, r in aws_ecr_repository.this : k => r.arn }
}

output "repository_names" {
  description = "Full repository names by short name."
  value       = { for k, r in aws_ecr_repository.this : k => r.name }
}

output "registry_id" {
  description = "Registry ID (the AWS account ID)."
  value       = data.aws_caller_identity.current.account_id
}

output "registry_url" {
  description = "Registry host name, for docker login."
  value       = split("/", values(aws_ecr_repository.this)[0].repository_url)[0]
}

output "docker_login_command" {
  description = "Command that logs Docker in to this registry."
  value       = "aws ecr get-login-password --region ${var.region} | docker login --username AWS --password-stdin ${split("/", values(aws_ecr_repository.this)[0].repository_url)[0]}"
}
