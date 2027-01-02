#!/usr/bin/env bash
# Negative controls. Run in the source Git repository, with the locked Flutter
# dependencies cached. No device, location stream, Android plugin or live HTTP.
set -euo pipefail
umask 077
export FLUTTER_SUPPRESS_ANALYTICS=true
out=$(mktemp -d "${TMPDIR:-/tmp}/outdoor-negative.XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
app=ConvoyMeshApp
a=d7aefab081e1ec225068091a4adad2163f82298f
b1=bb5fb09d8230fcd8e393830900fc1a5f47334b7b
b2=87ff722f3031da770e4f86069b722cc02e4a30a5
b3=be266cc32d920e586efa0e5477b1a44b0530f6cd
copy(){
  mkdir "$out/$1"
  git archive "$1" "$app" | tar -xf - -C "$out/$1"
  target="$out/$1/$app"
  (cd "$target"; flutter --no-version-check pub get --offline --enforce-lockfile >"$out/pub" 2>&1) || { tail "$out/pub";exit 1; }
  log="$out/$1.log"
}
negative(){
  local count=$1
  shift
  if (cd "$target"; flutter --no-version-check test --no-pub -r expanded "$@") >"$log" 2>&1; then
    echo "Missing expected negative"; exit 1
  fi
  grep -Fq 'Some tests failed.' "$log"
  test "$(grep -cF ' [E]' "$log")" = "$count"
}
copy "$a"
git show "$b1:$app/test/shared_trail_map_test.dart" >"$target/test/shared_trail_map_test.dart"
negative 5 test/shared_trail_map_test.dart
test "$(grep -cF 'Actual: MappedListIterable<Polyline, bool>:' "$log")" = 5
grep -Fq '[false, true, true]' "$log"
grep -Fq '[true, false, false]' "$log"
echo 'A + B1 tests: 5 expected failures including inverted authors'
copy "$b1"
git show "$b2:$app/test/map_privacy_test.dart" >"$target/test/map_privacy_test.dart"
negative 1 test/map_privacy_test.dart --plain-name 'no hidden or invented viewport'
grep -Fq 'Found 1 widget with type "TileLayer"' "$log"
refused=$(grep -cF 'failed with status 400' "$log")
echo "B1 + B2 sentinel: unexpected TileLayer. Flutter mock rejections=$refused"
# Mutation of the final code in the temporary copy only. Not a claim that
# the intermediate compass implementation was delivered in the +55 APK.
copy "$b3"
ui="$target/lib/design/map/designed_map_chrome.dart"
sed -i 's/^bool useMapSidebar(BoxConstraints box) => .*/bool useMapSidebar(BoxConstraints box) => false;/' "$ui"
grep -Fq 'bool useMapSidebar(BoxConstraints box) => false;' "$ui"
negative 2 test/map_privacy_test.dart --plain-name 'short landscape'
grep -Fq 'RenderFlex overflowed' "$log"
grep -Fq 'Found 0 widgets with text "© OpenStreetMap contributors"' "$log"
echo 'B3 with sidebar disabled: 2 expected failures, classic overflow and premium attribution covered'
