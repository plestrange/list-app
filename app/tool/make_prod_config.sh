#!/usr/bin/env bash
# Write prod.json: the settings production builds are compiled with
# (flutter build … --dart-define-from-file=prod.json). It names the Firebase project and
# apps, so it isn't committed; this rebuilds it from Terraform's outputs and Firebase.
set -euo pipefail
cd "$(dirname "$0")/.."

infra=../infra
project=$(terraform -chdir="$infra" output -raw project_id)
android_app=$(terraform -chdir="$infra" output -raw firebase_android_app_id)
web_app=$(terraform -chdir="$infra" output -raw firebase_web_app_id)

android=$(firebase apps:sdkconfig ANDROID "$android_app" --project "$project" 2>/dev/null)
web=$(firebase apps:sdkconfig WEB "$web_app" --project "$project" 2>/dev/null)

# Written to a temporary file and moved into place only if it all worked, so a failure
# (e.g. Google sign-in not on yet, so no web client) never leaves an empty prod.json behind.
tmp=$(mktemp prod.json.XXXXXX)
trap 'rm -f "$tmp"' EXIT
python3 - "$android" "$web" > "$tmp" <<'PY'
import json, sys

android, web = json.loads(sys.argv[1]), json.loads(sys.argv[2])
project = android["project_info"]
client = android["client"][0]
# Android's Google sign-in asks for a token addressed to the web OAuth client (type 3),
# which switching on Google sign-in in the Firebase console creates.
web_client = next(o for o in client["oauth_client"] if o["client_type"] == 3)
json.dump(
    {
        "FIREBASE_PROJECT_ID": project["project_id"],
        "FIREBASE_SENDER_ID": project["project_number"],
        "FIREBASE_ANDROID_API_KEY": client["api_key"][0]["current_key"],
        "FIREBASE_ANDROID_APP_ID": client["client_info"]["mobilesdk_app_id"],
        "GOOGLE_SERVER_CLIENT_ID": web_client["client_id"],
        "FIREBASE_AUTH_DOMAIN": web["authDomain"],
        "FIREBASE_WEB_API_KEY": web["apiKey"],
        "FIREBASE_WEB_APP_ID": web["appId"],
    },
    sys.stdout,
    indent=2,
)
PY
mv "$tmp" prod.json
echo "Wrote prod.json"
