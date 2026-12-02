locals {
  run_filter      = "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=one_of(${join(",", [for s in var.services : "\"${s}\""])})"
  promql_services = join("|", var.services)

  # Cloud Run system metrics, then the service's own metrics.
  charts = [
    { title = "Requests per second", metric = "run.googleapis.com/request_count", aligner = "ALIGN_RATE", reducer = "REDUCE_SUM", group = ["resource.label.service_name"] },
    { title = "Latency p50", metric = "run.googleapis.com/request_latencies", aligner = "ALIGN_DELTA", reducer = "REDUCE_PERCENTILE_50", group = ["resource.label.service_name"] },
    { title = "Latency p95", metric = "run.googleapis.com/request_latencies", aligner = "ALIGN_DELTA", reducer = "REDUCE_PERCENTILE_95", group = ["resource.label.service_name"] },
    { title = "Latency p99", metric = "run.googleapis.com/request_latencies", aligner = "ALIGN_DELTA", reducer = "REDUCE_PERCENTILE_99", group = ["resource.label.service_name"] },
    { title = "Instances", metric = "run.googleapis.com/container/instance_count", aligner = "ALIGN_MAX", reducer = "REDUCE_SUM", group = ["resource.label.service_name", "metric.label.state"] },
    { title = "Container startup latency p95", metric = "run.googleapis.com/container/startup_latencies", aligner = "ALIGN_DELTA", reducer = "REDUCE_PERCENTILE_95", group = ["resource.label.service_name"] },
    { title = "CPU utilization p95", metric = "run.googleapis.com/container/cpu/utilizations", aligner = "ALIGN_DELTA", reducer = "REDUCE_PERCENTILE_95", group = ["resource.label.service_name"] },
    { title = "Memory utilization p95", metric = "run.googleapis.com/container/memory/utilizations", aligner = "ALIGN_DELTA", reducer = "REDUCE_PERCENTILE_95", group = ["resource.label.service_name"] },
  ]

  chart_widgets = [for c in local.charts : {
    title = c.title
    xyChart = {
      dataSets = [{
        plotType = "LINE"
        timeSeriesQuery = {
          timeSeriesFilter = {
            filter = "metric.type=\"${c.metric}\" AND ${local.run_filter}"
            aggregation = {
              alignmentPeriod    = "60s"
              perSeriesAligner   = c.aligner
              crossSeriesReducer = c.reducer
              groupByFields      = c.group
            }
          }
        }
      }]
    }
  }]

  custom_widgets = [
    {
      title = "Server errors (5xx) per second"
      xyChart = {
        dataSets = [{
          plotType = "LINE"
          timeSeriesQuery = {
            prometheusQuery = "sum by (service_name) (rate(run_googleapis_com:request_count{monitored_resource=\"cloud_run_revision\",service_name=~\"${local.promql_services}\",response_code_class=\"5xx\"}[1m]))"
          }
        }]
      }
    },
    {
      title = "Classifications per category"
      xyChart = {
        dataSets = [{
          plotType = "STACKED_AREA"
          timeSeriesQuery = {
            timeSeriesFilter = {
              filter = "metric.type=\"custom.googleapis.com/triage/classifications\""
              aggregation = {
                alignmentPeriod    = "60s"
                perSeriesAligner   = "ALIGN_RATE"
                crossSeriesReducer = "REDUCE_SUM"
                groupByFields      = ["metric.label.category"]
              }
            }
          }
        }]
      }
    },
    {
      title = "Classification latency p95"
      xyChart = {
        dataSets = [{
          plotType = "LINE"
          timeSeriesQuery = {
            timeSeriesFilter = {
              filter = "metric.type=\"custom.googleapis.com/triage/classification_latency\""
              aggregation = {
                alignmentPeriod    = "60s"
                perSeriesAligner   = "ALIGN_DELTA"
                crossSeriesReducer = "REDUCE_PERCENTILE_95"
                groupByFields      = ["resource.label.job"]
              }
            }
          }
        }]
      }
    },
  ]
}

resource "google_monitoring_dashboard" "service" {
  project = var.project_id
  dashboard_json = jsonencode({
    displayName = "Elastic Triage"
    gridLayout = {
      columns = 2
      widgets = concat(local.chart_widgets, local.custom_widgets)
    }
  })
}

resource "google_monitoring_notification_channel" "email" {
  count        = var.alert_email == null ? 0 : 1
  project      = var.project_id
  display_name = "Elastic Triage alerts"
  type         = "email"
  labels = {
    email_address = var.alert_email
  }
}

locals {
  channels = google_monitoring_notification_channel.email[*].id
}

# Cloud Run services are detected by Service Monitoring; the SLOs attach to them.
resource "google_monitoring_service" "run" {
  for_each     = toset(var.services)
  project      = var.project_id
  service_id   = "${each.value}-slo"
  display_name = each.value

  basic_service {
    service_type = "CLOUD_RUN"
    service_labels = {
      service_name = each.value
      location     = var.region
    }
  }
}

resource "google_monitoring_slo" "availability" {
  for_each            = google_monitoring_service.run
  project             = var.project_id
  service             = each.value.service_id
  slo_id              = "availability"
  display_name        = "99.5 % of requests succeed"
  goal                = var.availability_goal
  rolling_period_days = var.slo_window_days

  basic_sli {
    availability {
      enabled = true
    }
  }
}

resource "google_monitoring_slo" "latency" {
  for_each            = google_monitoring_service.run
  project             = var.project_id
  service             = each.value.service_id
  slo_id              = "latency"
  display_name        = "95 % of requests under ${var.latency_threshold_ms} ms"
  goal                = var.latency_goal
  rolling_period_days = var.slo_window_days

  basic_sli {
    latency {
      threshold = "${var.latency_threshold_ms / 1000}s"
    }
  }
}

resource "google_monitoring_alert_policy" "server_errors" {
  project               = var.project_id
  display_name          = "Elastic Triage: 5xx above 1 %"
  combiner              = "OR"
  notification_channels = local.channels

  conditions {
    display_name = "5xx share over 5 minutes"
    condition_prometheus_query_language {
      query    = "sum by (service_name) (rate(run_googleapis_com:request_count{monitored_resource=\"cloud_run_revision\",service_name=~\"${local.promql_services}\",response_code_class=\"5xx\"}[5m])) / sum by (service_name) (rate(run_googleapis_com:request_count{monitored_resource=\"cloud_run_revision\",service_name=~\"${local.promql_services}\"}[5m])) > 0.01"
      duration = "300s"
    }
  }
}

resource "google_monitoring_alert_policy" "latency" {
  project               = var.project_id
  display_name          = "Elastic Triage: p95 above ${var.latency_threshold_ms} ms"
  combiner              = "OR"
  notification_channels = local.channels

  conditions {
    display_name = "p95 latency over 5 minutes"
    condition_prometheus_query_language {
      query    = "histogram_quantile(0.95, sum by (service_name, le) (rate(run_googleapis_com:request_latencies_bucket{monitored_resource=\"cloud_run_revision\",service_name=~\"${local.promql_services}\"}[5m]))) > ${var.latency_threshold_ms}"
      duration = "300s"
    }
  }
}

resource "google_monitoring_alert_policy" "burn_rate" {
  project               = var.project_id
  display_name          = "Elastic Triage: availability error budget burning fast"
  combiner              = "OR"
  notification_channels = local.channels

  dynamic "conditions" {
    for_each = google_monitoring_slo.availability
    content {
      display_name = "${conditions.key}: burn rate above ${var.burn_rate_threshold} over 1 h"
      condition_threshold {
        filter          = "select_slo_burn_rate(\"${conditions.value.id}\", \"3600s\")"
        comparison      = "COMPARISON_GT"
        threshold_value = var.burn_rate_threshold
        duration        = "0s"
      }
    }
  }
}

data "google_project" "this" {
  project_id = var.project_id
}

resource "google_billing_budget" "this" {
  count           = var.billing_account == null ? 0 : 1
  billing_account = var.billing_account
  display_name    = "Elastic Triage"

  budget_filter {
    projects = ["projects/${data.google_project.this.number}"]
  }

  amount {
    specified_amount {
      currency_code = var.budget_currency
      units         = tostring(var.budget_amount)
    }
  }

  dynamic "threshold_rules" {
    for_each = [0.5, 0.9, 1.0]
    content {
      threshold_percent = threshold_rules.value
    }
  }

  all_updates_rule {
    monitoring_notification_channels = local.channels
    disable_default_iam_recipients   = false
  }
}
