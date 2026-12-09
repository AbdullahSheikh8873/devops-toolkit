output "queue_url" {
  description = "Main queue URL, for SendMessage / ReceiveMessage."
  value       = aws_sqs_queue.this.url
}

output "queue_arn" {
  description = "Main queue ARN. Input sqs_subscriptions for messaging/sns, sqs_target_arn for messaging/eventbridge, dead_letter_target_arn for compute/lambda."
  value       = aws_sqs_queue.this.arn
}

output "queue_name" {
  description = "Main queue name (CloudWatch QueueName dimension)."
  value       = aws_sqs_queue.this.name
}

output "dlq_url" {
  description = "Dead-letter queue URL."
  value       = aws_sqs_queue.dlq.url
}

output "dlq_arn" {
  description = "Dead-letter queue ARN."
  value       = aws_sqs_queue.dlq.arn
}

output "dlq_name" {
  description = "Dead-letter queue name: alarm on its ApproximateNumberOfMessagesVisible."
  value       = aws_sqs_queue.dlq.name
}
