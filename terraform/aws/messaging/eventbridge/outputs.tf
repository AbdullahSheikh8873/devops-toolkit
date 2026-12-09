output "event_bus_name" {
  description = "Custom event bus name (PutEvents --event-bus-name)."
  value       = aws_cloudwatch_event_bus.this.name
}

output "event_bus_arn" {
  description = "Custom event bus ARN, for producer IAM policies (events:PutEvents)."
  value       = aws_cloudwatch_event_bus.this.arn
}

output "rule_name" {
  description = "Rule name."
  value       = aws_cloudwatch_event_rule.this.name
}

output "rule_arn" {
  description = "Rule ARN. Input eventbridge_rule_arns for messaging/sqs."
  value       = aws_cloudwatch_event_rule.this.arn
}

output "target_ids" {
  description = "Target IDs attached to the rule."
  value       = keys(local.targets)
}

output "dlq_url" {
  description = "Dead-letter queue URL (null when enable_dlq = false)."
  value       = var.enable_dlq ? aws_sqs_queue.dlq[0].url : null
}

output "dlq_arn" {
  description = "Dead-letter queue ARN (null when enable_dlq = false)."
  value       = var.enable_dlq ? aws_sqs_queue.dlq[0].arn : null
}

output "schedule_arn" {
  description = "EventBridge Scheduler schedule ARN (null when no schedule was created)."
  value       = local.create_schedule ? aws_scheduler_schedule.this[0].arn : null
}

output "scheduler_role_arn" {
  description = "IAM role used by the schedule (null when no schedule was created)."
  value       = local.create_schedule ? aws_iam_role.scheduler[0].arn : null
}

output "archive_arn" {
  description = "Event archive ARN (null when enable_archive = false)."
  value       = var.enable_archive ? aws_cloudwatch_event_archive.this[0].arn : null
}

output "test_event_command" {
  description = "AWS CLI command that puts an event matching the example pattern."
  value       = "aws events put-events --entries '[{\"EventBusName\":\"${aws_cloudwatch_event_bus.this.name}\",\"Source\":\"${var.project}.orders\",\"DetailType\":\"OrderPlaced\",\"Detail\":\"{\\\"orderId\\\":\\\"1001\\\"}\"}]'"
}
