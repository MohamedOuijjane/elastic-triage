variable "project_id" {
  description = "Google Cloud project."
  type        = string
}

variable "region" {
  description = "Cloud Run region."
  type        = string
}

variable "name" {
  description = "Service name."
  type        = string
}

variable "image" {
  description = "Image pinned by digest (…@sha256:…)."
  type        = string
  validation {
    condition     = can(regex("@sha256:[0-9a-f]{64}$", var.image))
    error_message = "The image must be pinned by digest."
  }
}

variable "service_account_email" {
  description = "Runtime service account."
  type        = string
}

variable "min_instances" {
  description = "Minimum instances. 0 lets the service scale to zero."
  type        = number
  default     = 0
}

variable "max_instances" {
  description = "Maximum instances."
  type        = number
  default     = 4
}

variable "concurrency" {
  description = "Requests served at once by one instance."
  type        = number
  default     = 20
}

variable "cpu" {
  description = "vCPU per instance."
  type        = string
  default     = "1"
}

variable "memory" {
  description = "Memory per instance."
  type        = string
  default     = "512Mi"
}

variable "request_timeout_seconds" {
  description = "Request timeout."
  type        = number
  default     = 30
}

variable "env" {
  description = "Extra environment variables."
  type        = map(string)
  default     = {}
}

variable "public" {
  description = "Allow unauthenticated invocations."
  type        = bool
  default     = true
}

variable "traffic" {
  description = "Traffic split. A null revision means the latest ready revision; a tag gives a dedicated URL."
  type = list(object({
    percent  = number
    revision = optional(string)
    tag      = optional(string)
  }))
  default = [{ percent = 100 }]
  validation {
    condition     = sum([for t in var.traffic : t.percent]) == 100
    error_message = "Traffic percentages must add up to 100."
  }
}
