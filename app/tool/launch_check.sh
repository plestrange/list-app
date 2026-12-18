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

# The app logs this once it has drawn its first screen (lib/main.dart). A live process
# isn't enough: if startup throws in Dart (Firebase or sign-in failing after R8, a bad
# prod.json), the process stays up on the splash screen and nothing reaches the crash log.
marker='Lists: first frame drawn'
drawn=
for _ in $(seq 1 30); do
  if grep -q "$marker" <<<"$(adb logcat -d -s flutter)"; then drawn=1; break; fi
  sleep 1
done
sleep 10 # then stay up a while, to catch a crash just after the first frame

if [ "$(adb get-state 2>/dev/null)" != device ]; then
  echo "adb lost the emulator (device offline), so nothing was checked: rerun the job." >&2
  exit 1
fi
crashes=$(adb logcat -d -b crash)
# Errors Flutter logged (brief format puts the level first, e.g. "E/flutter"), and any
# unhandled Dart exception, whichever tag it came under.
dart_errors=$(
  adb logcat -d -v brief -s flutter:E | grep -v '^--------- ' || true
  adb logcat -d | grep 'Unhandled Exception' || true
)
if [ -n "$crashes" ] || [ -n "$dart_errors" ] || [ -z "$drawn" ] ||
  [ -z "$(adb shell pidof "$app")" ]; then
  echo "The app crashed, hit an error, or never drew its first screen:" >&2
  echo "$crashes" >&2
  echo "$dart_errors" >&2
  [ -n "$drawn" ] || echo "No '$marker' in the log." >&2
  exit 1
fi
echo "Drew its first screen and still running 10 s later."
