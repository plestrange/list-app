output "project_id" {
  value = var.project_id
}

output "firebase_android_app_id" {
  value = google_firebase_android_app.phone.app_id
}

output "firebase_web_app_id" {
  value = google_firebase_web_app.browser.app_id
}

output "workload_identity_provider" {
  description = "For the workflows' google-github-actions/auth step."
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "deployer_service_account" {
  value = google_service_account.deployer.email
}
