#!/usr/bin/env bash
# From an executable source checkout, use an existing resolution of the lockfile.
set -euo pipefail
proof=$(cd "$(dirname "$0")" && pwd)
out=${1:?private output}
mkdir -p "$out"
out=$(cd "$out";pwd)
source_sha=${2:-$(git rev-parse HEAD)}
for file in "$proof"/gps_preview_*_test.dart; do test ! -e "ConvoyMeshApp/test/${file##*/}"; done
cp "$proof"/gps_preview_*_test.dart ConvoyMeshApp/test/
trap 'rm -f -- ConvoyMeshApp/test/gps_preview_{record,widget}_test.dart' EXIT
(
  cd ConvoyMeshApp
  dart analyze test/gps_preview_*_test.dart
  GPS_PROOF="$out/fixes.json" flutter --no-version-check test --no-pub -r expanded \
    test/gps_preview_record_test.dart > "$out/record.log" 2>&1
  grep -F '+5: All tests passed!' "$out/record.log"
  for burst in false true; do
    flutter --no-version-check test --no-pub -r expanded \
      --dart-define=BUILD_COMMIT="$source_sha" \
      --dart-define=CONVOY_APP_VERSION=0.7.7-outdoor+55 \
      --dart-define=CONVOY_SHARED_OUTING=true --dart-define=CONVOY_DEFAULT_OUTDOOR=true \
      --dart-define=CONVOY_WIFI_DIRECT_POSITIONS=true \
      --dart-define=CONVOY_DIAG_AUTO_CLOUD=false --dart-define=CONVOY_POSTHOG_TEMPORARILY_DISABLED=true \
      --dart-define=PREVIEW_BURST="$burst" test/gps_preview_widget_test.dart > "$out/$burst.log" 2>&1
    grep '^preview: burst=' "$out/$burst.log"
    grep -F '+1: All tests passed!' "$out/$burst.log"
  done
)
python3 -IB "$proof/smoke_host.py" "$out/fixes.json"
