output "service_urls" {
  description = "URL of each Cloud Run service."
  value       = { for k, s in module.service : k => s.uri }
}

output "registry" {
  description = "Artifact Registry path."
  value       = module.registry.path
}

output "workload_identity_provider" {
  description = "Value of the GCP_WIF_PROVIDER repository variable."
  value       = module.github.provider_name
}

output "deployer_service_account" {
  description = "Value of the GCP_DEPLOY_SA repository variable."
  value       = module.github.service_account_email
}

output "runtime_service_account" {
  description = "Runtime service account."
  value       = google_service_account.runtime.email
}
