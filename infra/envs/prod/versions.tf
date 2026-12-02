terraform {
  required_version = ">= 1.9"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.12"
    }
  }

  # Bucket given at init time: terraform init -backend-config=backend.hcl
  backend "gcs" {
    prefix = "elastic-triage/prod"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  # The budget API needs a quota project when called with user credentials.
  user_project_override = true
  billing_project       = var.project_id
}
