#!/usr/bin/env bash
# Opens a release build on a running emulator and fails if it crashes: catches what unit
# tests can't, like R8 removing code that's only reached by reflection (it crashed Dead
# Bug at launch on 2026-11-29).
#
#   tool/launch_check.sh path/to/app-release.apk
set -euo pipefail

apk=$1
app=com.plestrange.lists
adb install -r "$apk"
adb logcat -c
adb shell am start -W -n "$app/.MainActivity"
sleep 20

crashes=$(adb logcat -d -b crash)
if [ -n "$crashes" ] || [ -z "$(adb shell pidof "$app")" ]; then
  echo "The app crashed or isn't running:" >&2
  echo "$crashes" >&2
  exit 1
fi
echo "Opened and still running after 20 s."
