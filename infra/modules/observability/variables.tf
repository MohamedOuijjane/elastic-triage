variable "project_id" {
  description = "Google Cloud project."
  type        = string
}

variable "region" {
  description = "Region of the services."
  type        = string
}

variable "services" {
  description = "Cloud Run services to monitor."
  type        = list(string)
}

variable "alert_email" {
  description = "Address that receives alerts and budget notifications. Null to rely on billing admins only."
  type        = string
  default     = null
}

variable "availability_goal" {
  description = "Availability SLO."
  type        = number
  default     = 0.995
}

variable "latency_goal" {
  description = "Share of requests that must be faster than the latency threshold."
  type        = number
  default     = 0.95
}

variable "latency_threshold_ms" {
  description = "Latency SLO threshold."
  type        = number
  default     = 300
}

variable "slo_window_days" {
  description = "Rolling SLO window."
  type        = number
  default     = 28
}

variable "burn_rate_threshold" {
  description = "Availability burn rate that triggers an alert."
  type        = number
  default     = 10
}

variable "billing_account" {
  description = "Billing account for the budget (XXXXXX-XXXXXX-XXXXXX). Null skips the budget."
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
