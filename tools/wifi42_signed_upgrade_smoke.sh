#!/usr/bin/env bash
# The signing job keeps one exact APK and may retry only emulator transport loss.
set -euo pipefail

probe="$RUNNER_TEMP/convoy42-upgrade"
mkdir -p "$probe"
touch "$probe/started"
phase=package-identity
finish() {
  local result=$?
  if (( result != 0 )); then
    echo "::error::Signed upgrade failed in $phase (exit $result)"
    if [[ "$phase" != package-identity ]] && ! device_ready; then
      echo 'Android emulator is unavailable after the failure'
      touch "$probe/adb-lost"
    fi
  fi
}
device_ready() {
  [[ "$(timeout 10 adb shell getprop sys.boot_completed | tr -d '\r')" == 1 ]]
}
trap finish EXIT

sha256sum --check signed-42.sha256
phase=android-root-and-readiness
echo "Signed upgrade phase: $phase"
bash tools/android_require_root.sh
device_ready
timeout 15 adb shell am force-stop com.google.android.googlesdksetup
phase=android-egress-setup
echo "Signed upgrade phase: $phase"
timeout --kill-after=5 60 bash tools/wifi39_api35_probe.sh listeners
phase=signed-install-upgrade-and-smoke
echo "Signed upgrade phase: $phase"
export UPGRADE_EGRESS_PROBE="$PWD/tools/wifi39_api35_probe.sh"
UPGRADE_RELEASE_BASELINE=true UPGRADE_RELEASE_CANDIDATE=true EXPECTED_PRIVATE_DIAGNOSTICS=true EXPECTED_WIFI_POSITION_FLAG=true \
  timeout --kill-after=15 540 bash tools/android_wifi23_signed_upgrade.sh \
    "$RUNNER_TEMP/convoy-wifi42-private/Convoy-Outdoor-Beta-41.apk" Convoy-Outdoor-Beta-42.apk 41 42
