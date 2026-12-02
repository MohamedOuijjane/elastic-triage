output "dashboard_id" {
  description = "Cloud Monitoring dashboard."
  value       = google_monitoring_dashboard.service.id
}
