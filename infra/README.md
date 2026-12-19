# Lists infrastructure

Terraform for everything the app runs on, in its own GCP project (separate from Dead Bug's):

- **Firestore** `(default)` database in `us-west1`, with delete protection (`firestore.tf`) and
  nightly backups kept 7 days (`backups.tf`). Its security rules live in `../firestore.rules`
  and are deployed by GitHub Actions, not Terraform.
- **Firebase**: the project, Authentication (Identity Platform) and the Android app, with
  its API key restricted to the signed app and the services it uses (`firebase.tf`).
- **Phone builds**: App Distribution and the signing-key secrets (`phone.tf`).
- **Deploys from GitHub Actions**: the `lists-deployer` service account, which this
  repository's `main` branch signs in as through Workload Identity Federation (`ci.tf`).
- **Budget alert**: $5/month, emails at 50%, 90% and 100% (`budget.tf`).

Expected cost is $0/month: two people's lists fit well inside Firestore's free tier.

## Setup (once)

1. Tools: `brew install hashicorp/tap/terraform firebase-cli` and `brew install --cask gcloud-cli`.
2. Sign in: `gcloud auth login` and `gcloud auth application-default login`.
3. A GCP project with billing, and a bucket for Terraform's state:
   `gcloud storage buckets create gs://PROJECT-tfstate --location=us-west1 --uniform-bucket-level-access --public-access-prevention`
   then `gcloud storage buckets update gs://PROJECT-tfstate --versioning`.
4. The release signing key, kept outside the repo in `~/.config/lists/` (see below), and its
   SHA-1 in `android_sha1_hashes`.
5. Copy `terraform.tfvars.example` to `terraform.tfvars` and `backend.hcl.example` to
   `backend.hcl`, and fill them in. Neither is committed.
6. A new project needs three APIs on before Terraform's first plan can read it:
   `gcloud services enable serviceusage.googleapis.com cloudresourcemanager.googleapis.com billingbudgets.googleapis.com --project PROJECT`
7. `terraform init -backend-config=backend.hcl`, then `terraform plan -out=change.tfplan` and
   `terraform apply change.tfplan`.
8. `../app/tool/upload_signing_key.sh` puts the key into Secret Manager for CI.
9. In the Firebase console, switch on Google sign-in (below), then
   `./set_github_variables.sh`: it writes `../app/prod.json` (which needs sign-in on) and gives
   the GitHub Actions deploys their settings. Rerun it when an output changes.

## The signing key

Every phone build is signed with one key. Updates only install over a build signed with the
same key, so losing it means uninstalling the app (and its on-phone data) once.

```
mkdir -p ~/.config/lists && chmod 700 ~/.config/lists
openssl rand -base64 24 | tr -d '\n' > ~/.config/lists/android-upload.password
keytool -genkeypair -keystore ~/.config/lists/android-upload.p12 -storetype PKCS12 \
  -alias upload -keyalg RSA -keysize 4096 -validity 10000 \
  -storepass "$(cat ~/.config/lists/android-upload.password)" -dname "CN=Lists"
chmod 600 ~/.config/lists/*
keytool -list -v -keystore ~/.config/lists/android-upload.p12 \
  -storepass "$(cat ~/.config/lists/android-upload.password)" | grep SHA1
```

Put the SHA-1 in `android_sha1_hashes` in lowercase without colons. The copy in Secret
Manager (deletion-protected) is the backup.

## Changing it

```
terraform plan -out=change.tfplan
terraform apply change.tfplan
```

## Done by hand

- **API keys**: Google Cloud console → APIs & Services → Credentials shows "Lists Android
  app" and "Lists web app" (both restricted here), and Firebase's "Browser key (auto created
  by Firebase)", which nothing uses once the web app has its own key. Delete that one after
  the web version is signing in.

- **Google sign-in**: in the Firebase console, Authentication → Sign-in method → Google →
  Enable. This also creates its OAuth client, which Terraform can't.
- **App Distribution testers**: the group with the alias `phone`, made from the command line:
  `firebase appdistribution:group:create "Phone" phone --project PROJECT`, then
  `firebase appdistribution:testers:add EMAIL --group-alias phone --project PROJECT`
  (your partner joins in stage 5). Laptop calls need `GOOGLE_CLOUD_QUOTA_PROJECT=PROJECT`.
