locals {
  apis = [
    "artifactregistry.googleapis.com",
    "billingbudgets.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "cloudtrace.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "run.googleapis.com",
    "sts.googleapis.com",
    "telemetry.googleapis.com",
  ]

  services = merge(
    {
      jvm    = { name = "elastic-triage-jvm", image = var.jvm_image, min = 0 }
      native = { name = "elastic-triage-native", image = var.native_image, min = 0 }
    },
    # Pinned capacity for the fixed-versus-elastic benchmark. Billed while it exists.
    var.fixed_capacity_service ? {
      fixed = { name = "elastic-triage-fixed", image = var.jvm_image, min = 1 }
    } : {},
  )
}

resource "google_project_service" "apis" {
  for_each           = toset(local.apis)
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

module "registry" {
  source     = "../../modules/artifact-registry"
  project_id = var.project_id
  region     = var.region
  name       = "elastic-triage"
  depends_on = [google_project_service.apis]
}

resource "google_service_account" "runtime" {
  project      = var.project_id
  account_id   = "elastic-triage-runtime"
  display_name = "Elastic Triage runtime"
}

resource "google_project_iam_member" "runtime" {
  for_each = toset([
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/cloudtrace.agent",
    "roles/telemetry.tracesWriter",
  ])
  project = var.project_id
  role    = each.value
  member  = google_service_account.runtime.member
}

module "service" {
  for_each              = local.services
  source                = "../../modules/cloud-run-service"
  project_id            = var.project_id
  region                = var.region
  name                  = each.value.name
  image                 = each.value.image
  service_account_email = google_service_account.runtime.email
  min_instances         = each.value.min
  max_instances         = each.key == "fixed" ? 1 : 4
  traffic               = var.traffic
  depends_on            = [google_project_service.apis, google_project_iam_member.runtime]
}

module "github" {
  source                       = "../../modules/github-oidc"
  project_id                   = var.project_id
  region                       = var.region
  repository                   = var.github_repository
  repository_name              = "elastic-triage"
  services                     = [for s in module.service : s.name]
  runtime_service_account_name = google_service_account.runtime.name
  depends_on                   = [module.registry]
}

module "observability" {
  source          = "../../modules/observability"
  project_id      = var.project_id
  region          = var.region
  services        = [for s in module.service : s.name]
  alert_email     = var.alert_email
  billing_account = var.billing_account
  budget_amount   = var.budget_amount
  budget_currency = var.budget_currency
  depends_on      = [google_project_service.apis]
}
