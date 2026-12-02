variable "project_id" {
  description = "Google Cloud project."
  type        = string
}

variable "region" {
  description = "Location of the repository."
  type        = string
}

variable "name" {
  description = "Repository identifier."
  type        = string
}

variable "keep_count" {
  description = "Number of most recent images kept by the cleanup policy."
  type        = number
  default     = 10
}
