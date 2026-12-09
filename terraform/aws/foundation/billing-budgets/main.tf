locals {
  name_prefix = "${var.project}-${var.environment}"

  monthly_notifications = concat(
    [for t in var.actual_alert_thresholds : { threshold = t, type = "ACTUAL" }],
    [for t in var.forecast_alert_thresholds : { threshold = t, type = "FORECASTED" }],
  )

  anomaly_monitor_arn = var.create_anomaly_monitor ? try(aws_ce_anomaly_monitor.services[0].arn, null) : var.existing_anomaly_monitor_arn
}

# ---------------------------------------------------------------------------
# Monthly account-wide cost budget: 50/80/100% actual + 100% forecasted
# ---------------------------------------------------------------------------
resource "aws_budgets_budget" "monthly" {
  name         = "${local.name_prefix}-monthly-cost"
  budget_type  = "COST"
  limit_amount = format("%.2f", var.monthly_budget_limit)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "notification" {
    for_each = local.monthly_notifications

    content {
      comparison_operator        = "GREATER_THAN"
      threshold                  = notification.value.threshold
      threshold_type             = "PERCENTAGE"
      notification_type          = notification.value.type
      subscriber_email_addresses = var.alert_emails
    }
  }
}

# ---------------------------------------------------------------------------
# Optional per-service budgets (e.g. EC2)
# ---------------------------------------------------------------------------
resource "aws_budgets_budget" "service" {
  for_each = var.service_budgets

  name         = "${local.name_prefix}-${each.key}-monthly-cost"
  budget_type  = "COST"
  limit_amount = format("%.2f", each.value.limit)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  cost_filter {
    name   = "Service"
    values = [each.value.service]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = var.alert_emails
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = var.alert_emails
  }
}

# ---------------------------------------------------------------------------
# Cost Anomaly Detection (free): ML-based alerts for unusual spend per service
# ---------------------------------------------------------------------------
resource "aws_ce_anomaly_monitor" "services" {
  count = var.enable_anomaly_detection && var.create_anomaly_monitor ? 1 : 0

  name              = "${local.name_prefix}-services-monitor"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
}

resource "aws_ce_anomaly_subscription" "email" {
  count = var.enable_anomaly_detection ? 1 : 0

  name             = "${local.name_prefix}-anomaly-alerts"
  frequency        = var.anomaly_alert_frequency
  monitor_arn_list = [local.anomaly_monitor_arn]

  dynamic "subscriber" {
    for_each = var.alert_emails

    content {
      type    = "EMAIL"
      address = subscriber.value
    }
  }

  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      match_options = ["GREATER_THAN_OR_EQUAL"]
      values        = [tostring(var.anomaly_threshold_usd)]
    }
  }
}

# ---------------------------------------------------------------------------
# Optional: activate cost allocation tags (Project / Environment)
# ---------------------------------------------------------------------------
resource "aws_ce_cost_allocation_tag" "this" {
  for_each = var.activate_cost_allocation_tags ? toset(var.cost_allocation_tag_keys) : toset([])

  tag_key = each.value
  status  = "Active"
}
