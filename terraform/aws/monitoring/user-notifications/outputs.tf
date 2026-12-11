output "notification_configuration_arn" {
  description = "Notification configuration ARN."
  value       = aws_notifications_notification_configuration.this.arn
}

output "event_rule_arns" {
  description = "Event rule ARNs by key."
  value       = { for k, r in aws_notifications_event_rule.this : k => r.arn }
}

output "email_contact_arns" {
  description = "Email contact ARNs by key. Contacts must be activated through the verification email."
  value       = { for k, c in aws_notificationscontacts_email_contact.this : k => c.arn }
}

output "notification_hub_regions" {
  description = "Regions with a notification hub created by this folder."
  value       = keys(aws_notifications_notification_hub.this)
}

output "console_url" {
  description = "AWS User Notifications console (check delivery status and contact activation here)."
  value       = "https://console.aws.amazon.com/notifications/home"
}
