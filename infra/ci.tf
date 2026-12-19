# Deploys from GitHub Actions. A workflow on the main branch of var.github_repository signs
# in as the deployer service account through Workload Identity Federation: GitHub's token
# for the run is exchanged for a short-lived Google one, so no key is stored anywhere.
#
# The deployer can deploy Firestore rules and indexes (rules.yml), publish the web version to
# Firebase Hosting (app.yml), and sign and send phone builds to App Distribution (phone.tf).
# It can't change anything else; Terraform stays a manual step.

resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"
  depends_on                = [google_project_service.this]
}

# The workflows that sign in to Google Cloud. A new one has to be added here, then applied.
locals {
  signing_in_workflows = ["app.yml", "android-build.yml", "rules.yml"]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github"
  display_name                       = "GitHub"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }
  # Only the deploy workflows, on this repository's main branch, started by a push, the
  # schedule or by hand. Pull requests and other branches can't sign in, and neither can a
  # job started by a comment (the Claude workflows), which also runs as main.
  # job_workflow_ref names the workflow file whose job asks, so for app.yml's Android build it's
  # android-build.yml.
  attribute_condition = join(" && ", [
    "assertion.repository == '${var.github_repository}'",
    "assertion.ref == 'refs/heads/main'",
    "assertion.event_name in ['push', 'schedule', 'workflow_dispatch']",
    "assertion.job_workflow_ref in [${join(", ", [
      for f in local.signing_in_workflows : "'${var.github_repository}/.github/workflows/${f}@refs/heads/main'"
    ])}]",
  ])
}

resource "google_service_account" "deployer" {
  account_id   = "lists-deployer"
  display_name = "Lists deploys (GitHub Actions)"
  depends_on   = [google_project_service.this]
}

resource "google_service_account_iam_member" "github_is_deployer" {
  service_account_id = google_service_account.deployer.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.github_repository}"
}

resource "google_project_iam_member" "deployer" {
  for_each = toset([
    "roles/firebaserules.admin",               # deploy firestore.rules
    "roles/datastore.indexAdmin",              # deploy firestore.indexes.json
    "roles/serviceusage.serviceUsageConsumer", # the Firebase CLI checks the project's APIs
    "roles/firebase.viewer",                   # and looks the Firebase project up first
    "roles/firebasehosting.admin",             # publish the web version (app/tool/deploy_web.sh)
  ])
  project = var.project_id
  role    = each.value
  member  = google_service_account.deployer.member
}
