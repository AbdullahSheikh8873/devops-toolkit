output "replication_group_id" {
  description = "Replication group ID. Input for monitoring/cloudwatch (CacheClusterId dimension uses <id>-001 ...)."
  value       = aws_elasticache_replication_group.this.id
}

output "replication_group_arn" {
  description = "Replication group ARN."
  value       = aws_elasticache_replication_group.this.arn
}

output "primary_endpoint_address" {
  description = "Primary (read/write) endpoint host name."
  value       = aws_elasticache_replication_group.this.primary_endpoint_address
}

output "reader_endpoint_address" {
  description = "Reader endpoint host name (load-balances across replicas)."
  value       = aws_elasticache_replication_group.this.reader_endpoint_address
}

output "port" {
  description = "Port of the cache."
  value       = var.port
}

output "engine_version_actual" {
  description = "Running engine version."
  value       = aws_elasticache_replication_group.this.engine_version_actual
}

output "auth_secret_arn" {
  description = "Secrets Manager secret with auth_token, host, port and a rediss:// url. Grant secretsmanager:GetSecretValue on it to apps."
  value       = aws_secretsmanager_secret.auth.arn
}
