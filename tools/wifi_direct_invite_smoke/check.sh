#!/usr/bin/env bash
set -euo pipefail
package=com.example.convoy_mesh.wifilab
apk=${1:?emulator-only APK required}
timeout 90 adb install "$apk"
timeout 15 adb shell pm grant "$package" android.permission.ACCESS_COARSE_LOCATION
timeout 15 adb shell pm grant "$package" android.permission.ACCESS_FINE_LOCATION
timeout 15 adb shell pm grant "$package" android.permission.POST_NOTIFICATIONS
timeout 15 adb shell cmd location set-location-enabled true
timeout 15 adb logcat -c
markers() {
  timeout 15 adb logcat -d -s flutter | grep -E 'CONVOY_(OUTING|GPS|LAB|INVITE|SHARED)_ANDROID_' || true
}
timeout 20 adb shell am start -W -n "$package/com.example.convoy_mesh.MainActivity"
committed=false
for _ in {1..20}; do
  setup_log=$(markers)
  if [[ "$setup_log" == *CONVOY_INVITE_ANDROID_FAIL* ]]; then
    printf '%s\n' "$setup_log" >&2
    exit 1
  fi
  if [[ "$setup_log" == *CONVOY_OUTING_ANDROID_COMMITTED* ]]; then
    committed=true
    break
  fi
  sleep 1
done
if [[ "$committed" != true ]]; then
  echo 'No local archive commit received from Android' >&2
  markers >&2
  exit 1
fi
timeout 20 adb shell am force-stop "$package"
timeout 20 adb shell am start -W -n "$package/com.example.convoy_mesh.MainActivity"
for _ in {1..40}; do
  timeout 10 adb emu geo fix 10.7500 45.2500 >/dev/null
  outcome=$(timeout 15 adb logcat -d -s flutter | grep -E 'CONVOY_INVITE_ANDROID_(PASS|FAIL)' || true)
  if [[ "$outcome" == *CONVOY_INVITE_ANDROID_FAIL* ]]; then
    markers >&2
    exit 1
  fi
  if [[ "$outcome" == *CONVOY_INVITE_ANDROID_PASS* ]]; then
    log=$(timeout 15 adb logcat -d -s flutter)
    for check in CONVOY_SHARED_ANDROID_COMMITTED CONVOY_SHARED_ANDROID_RESTORED CONVOY_SHARED_ANDROID_WITHDRAWAL_PASS CONVOY_OUTING_ANDROID_COMMITTED CONVOY_OUTING_ANDROID_RESTORED CONVOY_OUTING_ANDROID_SCOPE_PASS CONVOY_OUTING_ANDROID_RECEIPT_PASS CONVOY_GPS_ANDROID_REATTACH_PASS CONVOY_LAB_ANDROID_EVENT_REATTACH_PASS CONVOY_LAB_ANDROID_LEASE_PASS; do
      grep -F "$check" <<< "$log"
    done
    printf '%s\n' "$outcome"
    timeout 20 adb uninstall "$package"
    exit 0
  fi
  sleep 2
done
echo 'No native invite result received from Android' >&2
markers >&2
exit 1
