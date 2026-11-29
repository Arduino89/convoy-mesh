#!/usr/bin/env bash
set -euo pipefail
package=com.example.convoy_mesh.wifilab
apk=${1:?emulator-only APK required}
timeout 90 adb install "$apk"
timeout 15 adb logcat -c
timeout 20 adb shell am start -W -n "$package/com.example.convoy_mesh.MainActivity"
for _ in {1..20}; do
  outcome=$(timeout 15 adb logcat -d -s flutter | grep -E 'CONVOY_INVITE_ANDROID_(PASS|FAIL)' || true)
  if [[ "$outcome" == *CONVOY_INVITE_ANDROID_FAIL* ]]; then
    printf '%s\n' "$outcome" >&2
    exit 1
  fi
  if [[ "$outcome" == *CONVOY_INVITE_ANDROID_PASS* ]]; then
    printf '%s\n' "$outcome"
    timeout 20 adb uninstall "$package"
    exit 0
  fi
  sleep 2
done
echo 'No native invite result received from Android' >&2
exit 1
