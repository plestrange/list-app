#!/usr/bin/env bash
# Put the phone app's signing key (~/.config/lists/android-upload.p12 and its password)
# into Secret Manager, where GitHub Actions reads it to sign App Distribution builds.
# Run once after `terraform apply` makes the secrets (infra/phone.tf), and again only if
# the key changes. A new key means uninstalling the app once and registering its
# fingerprint in android_sha1_hashes.
set -euo pipefail
cd "$(dirname "$0")/.."

dir=~/.config/lists
project=${GCP_PROJECT:-$(terraform -chdir=../infra output -raw project_id)}

gcloud secrets versions add android-upload-key --project "$project" \
  --data-file "$dir/android-upload.p12"
gcloud secrets versions add android-upload-password --project "$project" \
  --data-file "$dir/android-upload.password"
