output "name" {
  description = "Repository resource name."
  value       = google_artifact_registry_repository.this.name
}

output "path" {
  description = "Registry path for docker push and pull."
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.this.repository_id}"
}
