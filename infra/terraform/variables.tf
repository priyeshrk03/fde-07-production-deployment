variable "project_id" {
  description = "GCP project id to deploy into. Supplied via terraform.tfvars (never committed)."
  type        = string
}

variable "region" {
  description = "Region for Cloud Run and Artifact Registry."
  type        = string
  default     = "us-central1"
}

variable "service_name" {
  description = "Cloud Run service name; also used as a prefix for service accounts and secrets."
  type        = string
  default     = "fde07-rag"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{3,20}$", var.service_name))
    error_message = "service_name must be 4-21 chars of lowercase letters, digits and hyphens (it prefixes service-account ids)."
  }
}

variable "artifact_repository_id" {
  description = "Artifact Registry Docker repository id."
  type        = string
  default     = "fde07"
}

variable "image" {
  description = "Full image reference for the first deploy. Empty means <region>-docker.pkg.dev/<project>/<repo>/<service>:<image_tag>. After the first apply, CD owns the image (see lifecycle.ignore_changes)."
  type        = string
  default     = ""
}

variable "image_tag" {
  description = "Tag used when var.image is empty."
  type        = string
  default     = "latest"
}

variable "llm_provider" {
  description = "LLM_PROVIDER for the app: local (default, no keys), anthropic, gemini or openai."
  type        = string
  default     = "local"

  validation {
    condition     = contains(["local", "anthropic", "gemini", "openai"], var.llm_provider)
    error_message = "llm_provider must be one of local, anthropic, gemini, openai."
  }
}

variable "llm_secret_env_vars" {
  description = "Provider key env vars to back with Secret Manager, e.g. [\"ANTHROPIC_API_KEY\"]. Secret values are added out of band, never in Terraform."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for v in var.llm_secret_env_vars : contains(["ANTHROPIC_API_KEY", "GEMINI_API_KEY", "OPENAI_API_KEY"], v)])
    error_message = "Allowed values: ANTHROPIC_API_KEY, GEMINI_API_KEY, OPENAI_API_KEY."
  }
}

variable "extra_env" {
  description = "Additional non-secret env vars, e.g. { TOP_K = \"4\" }."
  type        = map(string)
  default     = {}
}

variable "min_instances" {
  description = "Minimum instances (0 = scale to zero)."
  type        = number
  default     = 0
}

variable "max_instances" {
  description = "Maximum instances (cost ceiling)."
  type        = number
  default     = 3
}

variable "concurrency" {
  description = "Max concurrent requests per instance."
  type        = number
  default     = 40
}

variable "cpu" {
  description = "CPU limit per instance."
  type        = string
  default     = "1"
}

variable "memory" {
  description = "Memory limit per instance."
  type        = string
  default     = "512Mi"
}

variable "ingress" {
  description = "Cloud Run ingress setting."
  type        = string
  default     = "INGRESS_TRAFFIC_ALL"
}

variable "allow_unauthenticated" {
  description = "Grant roles/run.invoker to allUsers. The app still enforces its own X-API-Key auth on /query."
  type        = bool
  default     = false
}

variable "deletion_protection" {
  description = "Protect the Cloud Run service from terraform destroy."
  type        = bool
  default     = true
}

variable "github_repository" {
  description = "owner/repo allowed to deploy via Workload Identity Federation, e.g. priyeshrk03/fde-07-production-deployment. Empty disables the WIF resources."
  type        = string
  default     = ""
}
