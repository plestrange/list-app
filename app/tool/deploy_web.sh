#!/usr/bin/env bash
# Build the web app with the production settings and publish it on Firebase Hosting
# (https://PROJECT.web.app). "no-cache" (firebase.json, next to this app) makes browsers
# check for a new version on every load, so a deploy shows up on the next refresh. GitHub
# Actions runs this on every push to main after the tests; it writes prod.json and sets
# GCP_PROJECT, since it has no Terraform state.
set -euo pipefail
cd "$(dirname "$0")/.."

[[ -f prod.json ]] || ./tool/make_prod_config.sh
project=${GCP_PROJECT:-$(terraform -chdir=../infra output -raw project_id)}

# Without these the site would publish fine and then fail to start in every browser.
python3 - <<'CHECK'
import json, sys
config = json.load(open("prod.json"))
missing = [k for k in ("FIREBASE_WEB_API_KEY", "FIREBASE_WEB_APP_ID", "FIREBASE_AUTH_DOMAIN")
           if not config.get(k)]
if missing:
    sys.exit(f"prod.json has no {', '.join(missing)}: rerun infra/set_github_variables.sh")
CHECK

flutter build web --release --dart-define-from-file=prod.json --output build/web-prod
# This folder's firebase.json (Hosting only), not the repository's (Firestore rules).
firebase deploy --only hosting --config firebase.json --project "$project"
