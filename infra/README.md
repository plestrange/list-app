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
6. `terraform init -backend-config=backend.hcl`, then `terraform apply`.
7. `../app/tool/upload_signing_key.sh` puts the key into Secret Manager for CI.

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

- **No unrestricted keys**: after the first apply, check Google Cloud console → APIs &
  Services → Credentials. Only "Lists Android app" should be there; delete any "auto created
  by Firebase" key.

- **Google sign-in**: in the Firebase console, Authentication → Sign-in method → Google →
  Enable. This also creates its OAuth client, which Terraform can't.
- **App Distribution testers**: in the Firebase console, App Distribution → Testers & Groups →
  add a group with the alias `phone` and add yourself (your partner joins in stage 5).
