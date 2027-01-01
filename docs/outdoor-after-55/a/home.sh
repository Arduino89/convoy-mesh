#!/usr/bin/env bash
set -euo pipefail
out=$1
mkdir -p "$out"
out=$(cd "$out";pwd)
cd ConvoyMeshApp
copy=$PWD/test/compare_chooser_synthetic_test.dart
test ! -e "$copy"
trap 'rm -f -- "$copy"' EXIT
sed '/^          expect(find.text(.*Avvia uscita Outdoor.*), findsOneWidget);$/a\          await capture("\\$style-chooser");
' test/outdoor_home_test.dart | sed 's/\\\$style-chooser/$style-chooser/g' > "$copy"
grep -q style-chooser "$copy"
flutter --no-version-check test --no-pub -r expanded --dart-define=HOME_BUILD=55 \
 --dart-define=HOME_PNG="$out" "$copy" >"$out/log" 2>&1 || { tail -30 "$out/log";exit 1; }
cd "$out"
sha256sum *-{320,390,chooser,create,join}-55.png > sums
test "$(wc -l < sums)" = 10
tail -1 log
