#!/usr/bin/env bash
# From a local clone with both source objects, Flutter 3.47.4 and cached packages.
set -euo pipefail
umask 077
export FLUTTER_SUPPRESS_ANALYTICS=true
proof=$(cd "$(dirname "$0")" && pwd)
repo=$(git rev-parse --show-toplevel)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
base=0211d69415c87ea210d38f5401e336541ff8e6f4
source55=7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa
for version in 54 55; do
  sha=$source55
  baseline=false
  if [[ $version == 54 ]]; then sha=$base; baseline=true; fi
  echo "Source $sha"
  mkdir "$tmp/$version"
  cd "$tmp/$version"
  git -C "$repo" archive "$sha" ConvoyMeshApp tools/android_smoke.sh | tar -xf -
  test "$(git hash-object tools/android_smoke.sh)" = 0cca03d0e6a84fc78f103bf3d747f89541d1899e
  cd ConvoyMeshApp
  grep -Fxq "version: 0.7.7-outdoor+$version" pubspec.yaml
  cp "$proof"/gps_preview_*_test.dart test/
  flutter --no-version-check pub get --offline --enforce-lockfile > ../pub.log
  dart analyze test/gps_preview_*_test.dart
  GPS_PROOF="$PWD/../fixes.json" flutter --no-version-check test --no-pub -r expanded \
    test/gps_preview_record_test.dart > ../record.log 2>&1
  grep -F '+5: All tests passed!' ../record.log
  for burst in false true; do
    flutter --no-version-check test --no-pub -r expanded \
      --dart-define=BUILD_COMMIT="$sha" --dart-define=BASELINE_54="$baseline" \
      --dart-define=CONVOY_APP_VERSION="0.7.7-outdoor+$version" \
      --dart-define=CONVOY_SHARED_OUTING=true --dart-define=CONVOY_DEFAULT_OUTDOOR=true \
      --dart-define=CONVOY_WIFI_DIRECT_LAB_INTEGRATED=true --dart-define=CONVOY_WIFI_DIRECT_POSITIONS=true \
      --dart-define=CONVOY_DIAG_AUTO_CLOUD=false --dart-define=CONVOY_POSTHOG_TEMPORARILY_DISABLED=true \
      --dart-define=PREVIEW_BURST="$burst" test/gps_preview_widget_test.dart > "../$burst.log" 2>&1
    grep '^preview: burst=' "../$burst.log"
    grep -F '+1: All tests passed!' "../$burst.log"
  done
  cd ..
  python3 -IB "$proof/smoke_host.py" fixes.json --original
done
cmp "$tmp/54/fixes.json" "$tmp/55/fixes.json"
git apply --check "$proof/preview.patch"
git apply "$proof/preview.patch"
test "$(git hash-object tools/android_smoke.sh)" = 4d874f8a02e954887a4298f0e970f4a3fcad0e94
bash -n tools/android_smoke.sh
python3 -IB "$proof/smoke_host.py" fixes.json
git apply -R "$proof/preview.patch"
test "$(git hash-object tools/android_smoke.sh)" = 0cca03d0e6a84fc78f103bf3d747f89541d1899e
echo 'Patch reversed OK'
