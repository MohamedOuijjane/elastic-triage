variable "project_id" {
  description = "Google Cloud project."
  type        = string
}

variable "region" {
  description = "Region of every regional resource."
  type        = string
  default     = "europe-west1"
}

variable "jvm_image" {
  description = "JVM image, pinned by digest."
  type        = string
}

variable "native_image" {
  description = "Native image, pinned by digest."
  type        = string
}

variable "traffic" {
  description = "Initial traffic split of each service; later releases are rolled out by the pipeline."
  type = list(object({
    percent  = number
    revision = optional(string)
    tag      = optional(string)
  }))
  default = [{ percent = 100 }]
}

variable "fixed_capacity_service" {
  description = "Adds a service pinned at one instance, for the fixed-versus-elastic benchmark. Billed while it exists."
  type        = bool
  default     = false
}

variable "github_repository" {
  description = "Repository allowed to deploy, as owner/name."
  type        = string
  default     = "MohamedOuijjane/elastic-triage"
}

variable "alert_email" {
  description = "Address for alerts and budget notifications."
  type        = string
  default     = null
}

variable "billing_account" {
  description = "Billing account of the project, for the budget."
  type        = string
  default     = null
}

variable "budget_amount" {
  description = "Monthly budget."
  type        = number
  default     = 5
}

variable "budget_currency" {
  description = "Currency of the billing account."
  type        = string
  default     = "EUR"
}
