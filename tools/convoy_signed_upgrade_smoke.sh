#!/usr/bin/env bash
# Reusable bounded Android 35 signed upgrade wrapper: preserves one exact signed APK
# and sets adb-lost only when emulator transport vanishes after package-identity.
set -euo pipefail

base_apk=${BASE_APK_PATH:?}
signed_apk=${SIGNED_APK_PATH:?}
signed_sha_file=${SIGNED_SHA256_FILE:?}
base_ver=${BASE_VERSION:?}
cand_ver=${CANDIDATE_VERSION:?}
shared_outing=${EXPECTED_SHARED_OUTING:?}
cloud_off=${EXPECTED_CLOUD_OFF:-true}

source "$(dirname "$0")/convoy_smoke_probe.sh"
phase=package-identity
start_smoke_probe convoy-signed-upgrade
device_ready() {
  [[ "$(timeout 10 adb shell getprop sys.boot_completed | tr -d '\r')" == 1 ]]
}


test -f "$base_apk"
sha256sum --check "$signed_sha_file"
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
UPGRADE_RELEASE_BASELINE=true UPGRADE_RELEASE_CANDIDATE=true \
  EXPECTED_PRIVATE_DIAGNOSTICS=true EXPECTED_WIFI_POSITION_FLAG=true \
  EXPECTED_CLOUD_OFF="$cloud_off" EXPECTED_SHARED_OUTING="$shared_outing" \
  timeout --kill-after=15 540 bash tools/android_wifi23_signed_upgrade.sh \
    "$base_apk" "$signed_apk" "$base_ver" "$cand_ver"
