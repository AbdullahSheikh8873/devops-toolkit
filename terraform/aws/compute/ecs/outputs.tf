output "cluster_name" {
  description = "ECS cluster name."
  value       = aws_ecs_cluster.this.name
}

output "cluster_arn" {
  description = "ECS cluster ARN."
  value       = aws_ecs_cluster.this.arn
}

output "service_name" {
  description = "ECS service name (for CodeDeploy / CodePipeline ECS deploy actions)."
  value       = local.service.name
}

output "deployment_controller" {
  description = "Deployment controller of the service: ECS (rolling) or CODE_DEPLOY (blue/green via cicd/codedeploy)."
  value       = var.deployment_controller
}

output "task_definition_arn" {
  description = "Task definition ARN including its revision."
  value       = aws_ecs_task_definition.this.arn
}

output "task_definition_family" {
  description = "Task definition family."
  value       = aws_ecs_task_definition.this.family
}

output "container_name" {
  description = "Container name in the task definition (needed for load balancer and pipeline image definitions)."
  value       = local.container_name
}

output "execution_role_arn" {
  description = "Task execution role ARN."
  value       = aws_iam_role.execution.arn
}

output "task_role_arn" {
  description = "Task role ARN (application permissions)."
  value       = aws_iam_role.task.arn
}

output "task_role_name" {
  description = "Task role name: attach more application policies to it."
  value       = aws_iam_role.task.name
}

output "log_group_name" {
  description = "CloudWatch log group of the containers."
  value       = aws_cloudwatch_log_group.this.name
}
