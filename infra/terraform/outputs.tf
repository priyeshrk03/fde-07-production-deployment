output "service_url" {
  description = "HTTPS URL of the Cloud Run service."
  value       = google_cloud_run_v2_service.app.uri
}

output "image_repository" {
  description = "Artifact Registry path that CD pushes images to."
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.images.repository_id}"
}

output "runtime_service_account" {
  description = "Service account the container runs as."
  value       = google_service_account.runtime.email
}

output "api_keys_secret_id" {
  description = "Secret Manager secret that holds config/api_keys.json for production (add a version out of band)."
  value       = google_secret_manager_secret.api_keys.secret_id
}

output "github_workload_identity_provider" {
  description = "Value for the GitHub secret GCP_WORKLOAD_IDENTITY_PROVIDER (null when WIF is disabled)."
  value       = try(google_iam_workload_identity_pool_provider.github[0].name, null)
}

output "github_deploy_service_account" {
  description = "Value for the GitHub secret GCP_DEPLOY_SERVICE_ACCOUNT (null when WIF is disabled)."
  value       = try(google_service_account.deployer[0].email, null)
}
