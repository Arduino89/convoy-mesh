#!/usr/bin/env bash
set -euo pipefail
out=$1
cd ConvoyMeshApp
flags=(CONVOY_DEFAULT_OUTDOOR=true CONVOY_SHARED_OUTING=true
  CONVOY_WIFI_DIRECT_POSITIONS=true CONVOY_DIAG_AUTO_CLOUD=false
  CONVOY_POSTHOG_TEMPORARILY_DISABLED=true CONVOY_APP_VERSION=0.7.7-outdoor+55
  BUILD_COMMIT=e4c0c1180edacc68e1e7bb5b409873008a500a7d)
if [[ "$2" == baseline ]]; then flags+=(CONVOY_WIFI_DIRECT_LAB_INTEGRATED=true); fi
for i in "${!flags[@]}"; do flags[$i]="--dart-define=$(printf %s "${flags[$i]}" |base64 -w 0)";done
flutter --no-version-check assemble -dTargetPlatform=android-arm64 -dBuildMode=release \
 -dTargetFile=lib/main.dart -dAndroidArchs=android-arm64 -dTrackWidgetCreation=false \
 "${flags[@]}" --output="$out" android_aot_bundle_release_android-arm64
find "$out" -name '*.so' -printf '%f %s\n'
