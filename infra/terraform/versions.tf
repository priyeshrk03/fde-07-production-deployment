terraform {
  required_version = ">= 1.6"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0, < 8.0"
    }
  }

  # Sketch: state is local by default. For a team, use a GCS backend, e.g.
  # backend "gcs" { bucket = "<your-state-bucket>"  prefix = "fde07" }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
