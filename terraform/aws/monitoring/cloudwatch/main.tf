locals {
  name_prefix = "${var.project}-${var.environment}"

  alarm_actions = var.alarm_topic_arns
  ok_actions    = var.send_ok_notifications ? var.alarm_topic_arns : []

  # Every metric alarm created below, for the composite alarm and the dashboard.
  metric_alarm_names = concat(
    [for a in aws_cloudwatch_metric_alarm.ec2_cpu : a.alarm_name],
    [for a in aws_cloudwatch_metric_alarm.alb_5xx : a.alarm_name],
    [for a in aws_cloudwatch_metric_alarm.rds_free_storage : a.alarm_name],
    [for a in aws_cloudwatch_metric_alarm.log_metric : a.alarm_name],
  )
  metric_alarm_arns = concat(
    [for a in aws_cloudwatch_metric_alarm.ec2_cpu : a.arn],
    [for a in aws_cloudwatch_metric_alarm.alb_5xx : a.arn],
    [for a in aws_cloudwatch_metric_alarm.rds_free_storage : a.arn],
    [for a in aws_cloudwatch_metric_alarm.log_metric : a.arn],
  )
  create_composite = var.enable_composite_alarm && (length(var.ec2_cpu_alarms) + length(var.alb_5xx_alarms) + length(var.rds_free_storage_alarms) + length(var.metric_filters)) > 0
}

# ---------------------------------------------------------------------------
# Log groups
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "this" {
  #checkov:skip=CKV_AWS_338:1-year retention is a cost decision; retention_in_days per log group sets it (14 days by default).
  #checkov:skip=CKV_AWS_158:CloudWatch Logs encrypts with an AWS-owned key by default; kms_key_arn per log group adds a customer-managed key.
  for_each = var.log_groups

  name              = "/${var.project}/${var.environment}/${each.key}"
  retention_in_days = each.value.retention_in_days
  kms_key_id        = each.value.kms_key_arn
  log_group_class   = each.value.log_group_class
}

# ---------------------------------------------------------------------------
# Metric filter + alarm example: count ERROR lines in a log group
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "this" {
  for_each = var.metric_filters

  name           = "${local.name_prefix}-${each.key}"
  log_group_name = each.value.log_group_key != null ? aws_cloudwatch_log_group.this[each.value.log_group_key].name : each.value.log_group_name
  pattern        = each.value.pattern

  metric_transformation {
    name          = coalesce(each.value.metric_name, each.key)
    namespace     = coalesce(each.value.namespace, "${var.project}/${var.environment}")
    value         = "1"
    default_value = "0"
    unit          = "Count"
  }
}

resource "aws_cloudwatch_metric_alarm" "log_metric" {
  for_each = var.metric_filters

  alarm_name          = "${local.name_prefix}-${each.key}"
  alarm_description   = "${each.key}: ${each.value.threshold} or more matching log lines in ${each.value.period / 60} minute(s)."
  namespace           = aws_cloudwatch_log_metric_filter.this[each.key].metric_transformation[0].namespace
  metric_name         = aws_cloudwatch_log_metric_filter.this[each.key].metric_transformation[0].name
  statistic           = "Sum"
  period              = each.value.period
  evaluation_periods  = 1
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.ok_actions
}

# ---------------------------------------------------------------------------
# EC2 CPU
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "ec2_cpu" {
  for_each = var.ec2_cpu_alarms

  alarm_name          = "${local.name_prefix}-ec2-cpu-${each.key}"
  alarm_description   = "EC2 ${each.value.instance_id}: average CPU >= ${each.value.threshold}% for ${each.value.evaluation_periods * each.value.period / 60} minutes."
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { InstanceId = each.value.instance_id }
  statistic           = "Average"
  period              = each.value.period
  evaluation_periods  = each.value.evaluation_periods
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "missing"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.ok_actions
}

# ---------------------------------------------------------------------------
# ALB 5xx
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "alb_5xx" {
  for_each = var.alb_5xx_alarms

  alarm_name          = "${local.name_prefix}-alb-5xx-${each.key}"
  alarm_description   = "ALB ${each.value.load_balancer_arn_suffix}: ${each.value.metric_name} >= ${each.value.threshold} in ${each.value.period / 60} minute(s)."
  namespace           = "AWS/ApplicationELB"
  metric_name         = each.value.metric_name
  dimensions          = { LoadBalancer = each.value.load_balancer_arn_suffix }
  statistic           = "Sum"
  period              = each.value.period
  evaluation_periods  = each.value.evaluation_periods
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching" # no requests = no errors
  alarm_actions       = local.alarm_actions
  ok_actions          = local.ok_actions
}

# ---------------------------------------------------------------------------
# RDS free storage
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "rds_free_storage" {
  for_each = var.rds_free_storage_alarms

  alarm_name          = "${local.name_prefix}-rds-free-storage-${each.key}"
  alarm_description   = "RDS ${each.value.db_instance_identifier}: free storage below ${each.value.threshold_gib} GiB."
  namespace           = "AWS/RDS"
  metric_name         = "FreeStorageSpace"
  dimensions          = { DBInstanceIdentifier = each.value.db_instance_identifier }
  statistic           = "Minimum"
  period              = 300
  evaluation_periods  = each.value.evaluation_periods
  threshold           = each.value.threshold_gib * 1024 * 1024 * 1024
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "missing"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.ok_actions
}

# ---------------------------------------------------------------------------
# Composite alarm example: one page when any of the alarms above fires
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_composite_alarm" "any" {
  count = local.create_composite ? 1 : 0

  alarm_name        = "${local.name_prefix}-any-alarm"
  alarm_description = "ALARM when any ${local.name_prefix} alarm is in ALARM. Route paging here and keep the child alarms action-free if you want one notification per incident."
  alarm_rule        = join(" OR ", [for n in local.metric_alarm_names : "ALARM(\"${n}\")"])
  alarm_actions     = local.alarm_actions
  ok_actions        = local.ok_actions
}

# ---------------------------------------------------------------------------
# Dashboard
# ---------------------------------------------------------------------------
locals {
  dashboard_widgets = concat(
    [
      {
        type   = "text"
        x      = 0
        y      = 0
        width  = 24
        height = 2
        properties = {
          markdown = "# ${local.name_prefix}\nManaged by Terraform (`terraform/aws/monitoring/cloudwatch`). Alarms send to: ${length(var.alarm_topic_arns) > 0 ? join(", ", var.alarm_topic_arns) : "no SNS topic configured"}."
        }
      },
    ],
    length(local.metric_alarm_arns) > 0 ? [
      {
        type   = "alarm"
        x      = 0
        y      = 2
        width  = 24
        height = 3
        properties = {
          title  = "Alarm status"
          alarms = local.metric_alarm_arns
        }
      },
    ] : [],
    length(var.ec2_cpu_alarms) > 0 ? [
      {
        type   = "metric"
        x      = 0
        y      = 5
        width  = 8
        height = 6
        properties = {
          title   = "EC2 CPU utilization (%)"
          region  = var.region
          view    = "timeSeries"
          stat    = "Average"
          period  = 300
          metrics = [for k, v in var.ec2_cpu_alarms : ["AWS/EC2", "CPUUtilization", "InstanceId", v.instance_id, { label = k }]]
          annotations = {
            horizontal = [{ label = "alarm", value = min([for v in values(var.ec2_cpu_alarms) : v.threshold]...) }]
          }
        }
      },
    ] : [],
    length(var.alb_5xx_alarms) > 0 ? [
      {
        type   = "metric"
        x      = 8
        y      = 5
        width  = 8
        height = 6
        properties = {
          title   = "ALB 5xx (count)"
          region  = var.region
          view    = "timeSeries"
          stat    = "Sum"
          period  = 300
          metrics = [for k, v in var.alb_5xx_alarms : ["AWS/ApplicationELB", v.metric_name, "LoadBalancer", v.load_balancer_arn_suffix, { label = k }]]
        }
      },
    ] : [],
    length(var.rds_free_storage_alarms) > 0 ? [
      {
        type   = "metric"
        x      = 16
        y      = 5
        width  = 8
        height = 6
        properties = {
          title   = "RDS free storage (bytes)"
          region  = var.region
          view    = "timeSeries"
          stat    = "Minimum"
          period  = 300
          metrics = [for k, v in var.rds_free_storage_alarms : ["AWS/RDS", "FreeStorageSpace", "DBInstanceIdentifier", v.db_instance_identifier, { label = k }]]
        }
      },
    ] : [],
    length(var.metric_filters) > 0 ? [
      {
        type   = "metric"
        x      = 0
        y      = 11
        width  = 12
        height = 6
        properties = {
          title  = "Log metric filters (matches)"
          region = var.region
          view   = "timeSeries"
          stat   = "Sum"
          period = 300
          metrics = [for k, f in aws_cloudwatch_log_metric_filter.this : [
            f.metric_transformation[0].namespace, f.metric_transformation[0].name, { label = k }
          ]]
        }
      },
    ] : [],
    length(var.log_groups) > 0 ? [
      {
        type   = "log"
        x      = 12
        y      = 11
        width  = 12
        height = 6
        properties = {
          title  = "Latest errors"
          region = var.region
          view   = "table"
          query  = "SOURCE ${join(" | SOURCE ", [for g in aws_cloudwatch_log_group.this : "'${g.name}'"])} | fields @timestamp, @log, @message | filter @message like /(?i)error/ | sort @timestamp desc | limit 50"
        }
      },
    ] : [],
  )
}

resource "aws_cloudwatch_dashboard" "this" {
  count = var.enable_dashboard ? 1 : 0

  dashboard_name = "${local.name_prefix}-overview"
  dashboard_body = jsonencode({ widgets = local.dashboard_widgets })
}
