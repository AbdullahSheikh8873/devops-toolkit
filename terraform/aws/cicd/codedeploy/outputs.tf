output "service_role_arn" {
  description = "CodeDeploy service role ARN."
  value       = aws_iam_role.this.arn
}

output "ec2_application_name" {
  description = "CodeDeploy application for EC2/ASG (null when ec2_deployment is null). Input codedeploy_application_name for cicd/codepipeline (deploy_target = codedeploy-ec2)."
  value       = one(aws_codedeploy_app.ec2[*].name)
}

output "ec2_deployment_group_name" {
  description = "EC2/ASG in-place deployment group (null when ec2_deployment is null)."
  value       = one(aws_codedeploy_deployment_group.ec2[*].deployment_group_name)
}

output "ecs_application_name" {
  description = "CodeDeploy application for ECS (null when ecs_deployment is null). Input codedeploy_application_name for cicd/codepipeline (deploy_target = codedeploy-ecs)."
  value       = one(aws_codedeploy_app.ecs[*].name)
}

output "ecs_deployment_group_name" {
  description = "ECS blue/green deployment group (null when ecs_deployment is null)."
  value       = one(aws_codedeploy_deployment_group.ecs[*].deployment_group_name)
}
