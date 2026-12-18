#!/usr/bin/env bash
# Build the phone app with the production settings, signed with the release key, and send
# it to Firebase App Distribution. App Tester on each phone then offers it to install,
# keeping the app's data. GitHub Actions runs this on every push to main; it writes
# prod.json, sets GCP_PROJECT and passes the APK it built and checked (see app.yml).
#
# BUILD_NUMBER becomes Android's version code, which must go up with each build, or the
# phone refuses the update. CI uses its run number plus 100; from the laptop, set one above
# the last CI build.
#
#   tool/distribute_phone.sh [path/to/app-release.apk]
set -euo pipefail
cd "$(dirname "$0")/.."

[[ -f prod.json ]] || ./tool/make_prod_config.sh
project=${GCP_PROJECT:-$(terraform -chdir=../infra output -raw project_id)}
android_app=$(python3 -c 'import json; print(json.load(open("prod.json"))["FIREBASE_ANDROID_APP_ID"])')
# App Distribution refuses personal (laptop) credentials without a quota project.
export GOOGLE_CLOUD_QUOTA_PROJECT=${GOOGLE_CLOUD_QUOTA_PROJECT:-$project}
notes=${RELEASE_NOTES:-$(git log -1 --format=%s)}

apk=${1:-}
if [[ -z $apk ]]; then
  : "${BUILD_NUMBER:?Set BUILD_NUMBER above the last CI build}"
  # arm64 only (every recent phone), a third the size of the all-in-one APK.
  flutter build apk --release --dart-define-from-file=prod.json --target-platform android-arm64 \
    --build-number "$BUILD_NUMBER"
  apk=build/app/outputs/flutter-apk/app-release.apk
fi
firebase appdistribution:distribute "$apk" \
  --project "$project" --app "$android_app" --groups phone --release-notes "$notes"
