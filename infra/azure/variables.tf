variable "subscription_id" {
  description = "Azure subscription."
  type        = string
}

variable "location" {
  description = "Region of every resource."
  type        = string
  default     = "francecentral"
}

variable "name" {
  description = "Base name of the resources."
  type        = string
  default     = "elastic-triage"
}

variable "native_image" {
  description = "Native image in the registry, pinned by digest. The Container Apps are created once it is set; later releases are rolled out by `make azure-deploy`."
  type        = string
  default     = null
}

variable "cpu" {
  description = "vCPU per replica (Consumption profile: memory is twice the CPU in GiB)."
  type        = number
  default     = 1
}

variable "memory" {
  description = "Memory per replica."
  type        = string
  default     = "2Gi"
}

variable "max_replicas" {
  description = "Upper bound of the elastic app."
  type        = number
  default     = 4
}

variable "concurrent_requests" {
  description = "Concurrent requests per replica before another one is added."
  type        = number
  default     = 20
}

variable "fixed_capacity_app" {
  description = "Adds an app pinned at one replica, for the fixed-versus-elastic benchmark. Billed while it exists: destroy it after the comparison."
  type        = bool
  default     = false
}

variable "budget_amount" {
  description = "Monthly budget of the subscription, in its billing currency."
  type        = number
  default     = 10
}

variable "budget_start_date" {
  description = "First day of the first budget month (YYYY-MM-01). Defaults to the current month."
  type        = string
  default     = null
}

variable "budget_contact_emails" {
  description = "Addresses notified by the budget, in addition to the subscription owners."
  type        = list(string)
  default     = []
}

variable "github_repository" {
  description = "Repository allowed to deploy, as owner/name."
  type        = string
  default     = "MohamedOuijjane/elastic-triage"
}

variable "github_owner_id" {
  description = "Numeric id of the repository owner, part of the OIDC subject (gh api users/<owner> -q .id)."
  type        = number
  default     = 153356478
}

variable "github_repository_id" {
  description = "Numeric id of the repository, part of the OIDC subject (gh api repos/<owner>/<name> -q .id)."
  type        = number
  default     = 1480005568
}

variable "github_environment" {
  description = "GitHub environment of the release job; its deployment rule only admits v* tags."
  type        = string
  default     = "azure"
}
