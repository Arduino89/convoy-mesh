#!/usr/bin/env bash
# Synthetic widget renders from the executable root. Does not use Android or tiles.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
mkdir -p "$1"
out=$(cd "$1";pwd)
cd ConvoyMeshApp
copy=$PWD/test/preview_map_after55_test.dart
test ! -e "$copy"
trap 'rm -f -- "$copy"' EXIT
cp "$here/preview_map_after55_test.dart" "$copy"
dart analyze "$copy"
flutter --no-version-check test --no-pub -r expanded --dart-define=RENDER_PREVIEWS=true \
 --dart-define=PREVIEW_DIR="$out" --dart-define=FLUTTER_SDK_ROOT="$FLUTTER_ROOT" "$copy"
(cd "$out";sha256sum tracks.png compass.png legend.png)
