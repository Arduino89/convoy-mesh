#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/convoy_smoke_probe.sh"
case "${1:?}" in
  outdoor)
    phase=apk-integrity
    start_smoke_probe convoy-candidate-outdoor
    sha256sum --check candidate-pre-smoke.sha256
    phase=android-smoke
    grep -Fq 'CANDIDATE_EGRESS_PROBE' candidate-source/tools/android_smoke.sh
    export CANDIDATE_EGRESS_PROBE="$PWD/tools/wifi39_api35_probe.sh"
    timeout 60 bash "$CANDIDATE_EGRESS_PROBE" listeners
    timeout 15 adb shell am force-stop com.google.android.googlesdksetup
    OUTDOOR_RELEASE_SMOKE=true EXPECTED_WIFI_POSITION_FLAG=true \
      EXPECTED_SHARED_OUTING="${2:?}" \
      EXPECTED_OUTDOOR_VERSION="0.7.7-outdoor+${3:?}" \
      EXPECTED_BUILD_COMMIT="${4:?}" \
      timeout --kill-after=15 540 bash candidate-source/tools/android_smoke.sh \
        candidate-source/ConvoyMeshApp/build/app/outputs/flutter-apk/app-release.apk \
        com.example.convoy_mesh.outdoor
    ;;
  invite)
    phase=invite
    start_smoke_probe convoy-candidate-invite
    timeout --kill-after=15 420 bash candidate-source/tools/wifi_direct_invite_smoke/check.sh "$RUNNER_TEMP/convoy-invite-test.apk"
    ;;
  *) exit 2 ;;
esac
