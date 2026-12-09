output "table_name" {
  description = "Table name, for the app configuration."
  value       = aws_dynamodb_table.this.name
}

output "table_arn" {
  description = "Table ARN, for IAM policies (add /index/* for the indexes)."
  value       = aws_dynamodb_table.this.arn
}

output "stream_arn" {
  description = "DynamoDB Streams ARN, for a Lambda event source mapping (null when streams are off)."
  value       = var.stream_view_type != null ? aws_dynamodb_table.this.stream_arn : null
}

output "hash_key" {
  description = "Partition key attribute name."
  value       = aws_dynamodb_table.this.hash_key
}

output "range_key" {
  description = "Sort key attribute name (null when the table has no sort key)."
  value       = aws_dynamodb_table.this.range_key
}

output "global_secondary_index_names" {
  description = "Names of the global secondary indexes."
  value       = keys(var.global_secondary_indexes)
}
