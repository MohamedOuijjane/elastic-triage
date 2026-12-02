output "provider_name" {
  description = "Workload identity provider, for google-github-actions/auth."
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "service_account_email" {
  description = "Deploy service account."
  value       = google_service_account.deployer.email
}
