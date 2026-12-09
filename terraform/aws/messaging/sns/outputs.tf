output "topic_arn" {
  description = "Topic ARN. Input sns_topic_arns for messaging/sqs, sns_target_arn for messaging/eventbridge, alarm actions for monitoring/cloudwatch."
  value       = aws_sns_topic.this.arn
}

output "topic_name" {
  description = "Topic name."
  value       = aws_sns_topic.this.name
}

output "email_subscription_arns" {
  description = "Email subscription ARNs by address (\"pending confirmation\" until the recipient confirms)."
  value       = { for e, s in aws_sns_topic_subscription.email : e => s.arn }
}

output "sqs_subscription_arns" {
  description = "SQS subscription ARNs by key."
  value       = { for k, s in aws_sns_topic_subscription.sqs : k => s.arn }
}

output "lambda_subscription_arns" {
  description = "Lambda subscription ARNs by key."
  value       = { for k, s in aws_sns_topic_subscription.lambda : k => s.arn }
}
