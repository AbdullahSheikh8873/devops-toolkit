output "alb_security_group_id" {
  description = "Security group for Application Load Balancers (80/443 from the internet)."
  value       = aws_security_group.alb.id
}

output "app_security_group_id" {
  description = "Security group for the web/app tier (EC2, ASG, ECS tasks): reachable from the ALB only."
  value       = aws_security_group.app.id
}

output "bastion_security_group_id" {
  description = "Security group for a bastion host (SSH from ssh_allowed_cidrs)."
  value       = aws_security_group.bastion.id
}

output "database_security_group_id" {
  description = "Security group for RDS/Aurora: database port from the app tier only."
  value       = aws_security_group.database.id
}

output "redis_security_group_id" {
  description = "Security group for ElastiCache Redis/Valkey: cache port from the app tier only."
  value       = aws_security_group.redis.id
}

output "efs_security_group_id" {
  description = "Security group for EFS mount targets: NFS from the app tier only."
  value       = aws_security_group.efs.id
}

output "security_group_ids" {
  description = "All security group IDs keyed by tier (alb, app, bastion, database, redis, efs)."
  value = {
    alb      = aws_security_group.alb.id
    app      = aws_security_group.app.id
    bastion  = aws_security_group.bastion.id
    database = aws_security_group.database.id
    redis    = aws_security_group.redis.id
    efs      = aws_security_group.efs.id
  }
}

output "database_port" {
  description = "Database port opened on the database security group."
  value       = local.database_port
}
