output "db_instance_identifier" {
  description = "DB instance identifier. Input for monitoring/cloudwatch (DBInstanceIdentifier dimension)."
  value       = aws_db_instance.this.identifier
}

output "db_instance_arn" {
  description = "DB instance ARN."
  value       = aws_db_instance.this.arn
}

output "endpoint" {
  description = "Connection endpoint (host:port)."
  value       = aws_db_instance.this.endpoint
}

output "address" {
  description = "Host name of the database."
  value       = aws_db_instance.this.address
}

output "port" {
  description = "Listener port."
  value       = aws_db_instance.this.port
}

output "engine_version_actual" {
  description = "Running engine version (major.minor)."
  value       = aws_db_instance.this.engine_version_actual
}

output "db_name" {
  description = "Initial database name."
  value       = aws_db_instance.this.db_name
}

output "master_username" {
  description = "Master user name."
  value       = aws_db_instance.this.username
}

output "master_user_secret_arn" {
  description = "Secrets Manager secret with the master password (JSON keys username, password). Grant secretsmanager:GetSecretValue on it to apps."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}

output "db_subnet_group_name" {
  description = "DB subnet group name."
  value       = aws_db_subnet_group.this.name
}

output "parameter_group_name" {
  description = "DB parameter group name."
  value       = aws_db_parameter_group.this.name
}

output "log_group_names" {
  description = "CloudWatch log groups receiving the exported database logs."
  value       = [for lg in aws_cloudwatch_log_group.this : lg.name]
}
