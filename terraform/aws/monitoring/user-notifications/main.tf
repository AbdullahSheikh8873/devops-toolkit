locals {
  name_prefix = "${var.project}-${var.environment}"

  # Event rules default to every hub region when they do not list their own.
  rule_regions = { for k, r in var.event_rules : k => coalesce(r.regions, var.hub_regions) }
}

# ---------------------------------------------------------------------------
# Notification hubs: where User Notifications stores and replicates data.
# One set per account; the first hub must exist before anything else.
# ---------------------------------------------------------------------------
resource "aws_notifications_notification_hub" "this" {
  for_each = var.create_notification_hubs ? toset(var.hub_regions) : toset([])

  notification_hub_region = each.value
}

# ---------------------------------------------------------------------------
# Email contacts: AWS sends a verification email; the contact stays inactive
# until the recipient clicks the link.
# ---------------------------------------------------------------------------
resource "aws_notificationscontacts_email_contact" "this" {
  for_each = var.email_contacts

  name          = "${local.name_prefix}-${each.key}"
  email_address = each.value
}

# ---------------------------------------------------------------------------
# Notification configuration + event rules
# ---------------------------------------------------------------------------
resource "aws_notifications_notification_configuration" "this" {
  name                 = "${local.name_prefix}-${var.name}"
  description          = coalesce(var.description, "${local.name_prefix} notifications managed by Terraform.")
  aggregation_duration = var.aggregation_duration

  depends_on = [aws_notifications_notification_hub.this]
}

resource "aws_notifications_event_rule" "this" {
  for_each = var.event_rules

  notification_configuration_arn = aws_notifications_notification_configuration.this.arn
  source                         = each.value.source
  event_type                     = each.value.event_type
  event_pattern                  = each.value.event_pattern
  regions                        = local.rule_regions[each.key]
}

resource "aws_notifications_channel_association" "email" {
  for_each = aws_notificationscontacts_email_contact.this

  arn                            = each.value.arn
  notification_configuration_arn = aws_notifications_notification_configuration.this.arn
}
