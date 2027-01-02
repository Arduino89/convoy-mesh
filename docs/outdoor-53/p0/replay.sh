#!/usr/bin/env bash
# From the PR checkout. Make a separate detached checkout, never switch the PR.
set -euo pipefail
umask 077
proof=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(git rev-parse --show-toplevel)
src=fb091f1dfff0c23c3a8d374b8b1130d51eca7cf5
tree=3baa9a371a3c1af53ded4206ce456c93329441f7
A=ConvoyMeshApp
R=experiments/wifi_direct_offline_lab/field50
U=$A/android/app/src/test/kotlin/com/example/convoy_mesh
: "${KIT:?absolute path to field50 Kotlin kit}" "${ANDROID_HOME:?}" "${FLUTTER_ROOT:?}"
export PATH="$FLUTTER_ROOT/bin:$ANDROID_HOME/platform-tools:$PATH"
command -v sqlite3 >/dev/null
git cat-file -e "$src^{commit}"
out=$(mktemp -d "${TMPDIR:-/tmp}/convoy-p0.XXXXXXXX")
echo "Local logs $out"
git worktree add --quiet --detach "$out/replay" "$src"
cleanup() {
  cd "$repo"
  git worktree remove --force "$out/replay"
}
trap cleanup EXIT
cd "$out/replay"
git apply --index "$proof/tests.patch"
git apply --check --index "$proof/fix.patch"
(cd "$A" && flutter --no-version-check pub get --offline --enforce-lockfile >"$out/pub.log")
sed -n '2,4p' "$R/strumenti.sha256" | (cd "$KIT" && sha256sum -c -)
export FIELD_SQL=1
dir=$(bash "$R/prepare.sh" "$PWD/$A" "$KIT")
export CONVOY_FIXTURE_CP=$(cat "$dir/cp")
cp "$R"/{bank,field_test,upgrade,reentry,recovery,p0_test}.dart "$dir/"
sed -n '/^class _LocationPlatform /,/^class _Harness /{ /^class _Harness /!p; }' "$A/test/location_service_contract_test.dart" >> "$dir/field_test.dart"
test_flutter() (
  cd "$A"
  flutter --no-version-check test --no-pub -r expanded --concurrency=2 "$@"
)
bank() (
  export CASE="$1" BANK_NET="$2" FLAGS=11 ORDER=012
  BANK_STATE=$(mktemp -d "$dir/state.XXXXXXXX")
  export BANK_STATE
  test_flutter "$dir/p0_test.dart"
)
red() {
  local name=$1 needle=$2 status=0
  shift 2
  "$@" >"$out/$name.log" 2>&1 || status=$?
  echo "$name exit=$status"
  test "$status" = 1
  grep -F "$needle" "$out/$name.log"
  grep -F 'Some tests failed' "$out/$name.log"
}
red unit-red '+2 -3:' test_flutter test/shared_outing_controller_test.dart --plain-name 'P0 '
grep -F 'two disabled starts (false) [E]' "$out/unit-red.log"
grep -F 'two disabled starts (true) [E]' "$out/unit-red.log"
grep -F 'after an empty offer [E]' "$out/unit-red.log"
red wifi-red 'readyAfterDisabled scans=0 offers=1' bank p0Wifi 141
grep -F 'owner cannot find a surviving pair' "$out/wifi-red.log"
red rot-red 'third scans=0 offers=2' bank p0Rotation 142
grep -F 'third must search after an empty private offer' "$out/rot-red.log"
git apply --index "$proof/fix.patch"
git diff --cached --check
test "$(git write-tree)" = "$tree"
echo "Patched tree $tree"
test_flutter test/shared_outing_controller_test.dart test/wifi_direct_android_sequence_test.dart >"$out/flutter.log" 2>&1
tail -1 "$out/flutter.log"
(cd "$A" && dart analyze lib/ledger/shared_outing_controller.dart test/shared_outing_controller_test.dart "$dir/p0_test.dart" "$dir/bank.dart") | tee "$out/analyze.log"
bank p0Wifi 143 >"$out/wifi-green.log" 2>&1
grep -E 'GATE|All tests passed' "$out/wifi-green.log"
bank p0Rotation 144 >"$out/rot-green.log" 2>&1
grep -E 'GATE|All tests passed' "$out/rot-green.log"
(
cp=$(cat "$dir/cp"):$KIT/junit-4.13.2.jar:$KIT/hamcrest-core-1.3.jar
pkg=com.example.convoy_mesh
mkdir -p "$dir/check" "$dir/envelopes"
javac -cp "$cp" -d "$dir/check" docs/outdoor-53/{RadioProbe.java,b531/LateProbe.java}
java -cp "$dir/check:$cp" $pkg.RadioProbe
java -cp "$dir/check:$cp" $pkg.LateProbe "$dir/envelopes"
"$KIT/kotlinc/bin/kotlinc" -jvm-target 17 -Xfriend-paths="$dir/compiled" -cp "$cp" -d "$dir/check" "$U"/{WifiDirectSessionTest,WifiDirectCleanupTest,SharedOutingIntegrationTest}.kt
java -cp "$dir/check:$cp" org.junit.runner.JUnitCore $pkg.{WifiDirectSessionTest,WifiDirectCleanupTest,SharedOutingIntegrationTest}
) | tee "$out/jvm.log"
test "$(git write-tree)" = "$tree"
git diff --exit-code
echo "P0 host replay passed. RF_UNVERIFIED"
