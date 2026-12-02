variable "project_id" {
  description = "Google Cloud project."
  type        = string
}

variable "region" {
  description = "Region of the registry and services."
  type        = string
}

variable "repository" {
  description = "GitHub repository allowed to deploy, as owner/name."
  type        = string
}

variable "pool_id" {
  description = "Workload identity pool identifier."
  type        = string
  default     = "github"
}

variable "deployer_account_id" {
  description = "Account identifier of the deploy service account."
  type        = string
  default     = "elastic-triage-deployer"
}

variable "repository_name" {
  description = "Artifact Registry repository the pipeline pushes to."
  type        = string
}

variable "services" {
  description = "Cloud Run services the pipeline deploys."
  type        = list(string)
}

variable "runtime_service_account_name" {
  description = "Resource name of the runtime service account."
  type        = string
}
