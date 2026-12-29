#!/usr/bin/env bash
# Host only. Existing +54 object and offline Flutter and field50 SDK caches required.
set -euo pipefail
umask 077
proof=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(git rev-parse --show-toplevel)
src=0211d69415c87ea210d38f5401e336541ff8e6f4
tree=e9cd9717161153e1bc342bc262baeaf8a4657fa2
A=ConvoyMeshApp
R=experiments/wifi_direct_offline_lab/field50
K=$A/android/app/src/main/kotlin/com/example/convoy_mesh
U=$A/android/app/src/test/kotlin/com/example/convoy_mesh
: "${KIT:?field50 Kotlin kit}" "${ANDROID_HOME:?}" "${FLUTTER_ROOT:?}"
export PATH="$FLUTTER_ROOT/bin:$ANDROID_HOME/platform-tools:$PATH"
command -v sqlite3 >/dev/null
test "$(git rev-parse "$src^{tree}")" = 2ede813f8284ded231a8ce859e401f5e227212ae
out=$(mktemp -d "${TMPDIR:-/tmp}/convoy-b6.XXXXXXXX")
echo "Local logs $out"
git worktree add --quiet --detach "$out/replay" "$src"
cleanup() {
  cd "$repo"
  git worktree remove --force "$out/replay"
}
trap cleanup EXIT
cd "$out/replay"
git apply --check --index "$proof/startup.patch"
sed -n '2,4p' "$R/strumenti.sha256" | (cd "$KIT" && sha256sum -c -)
(cd "$A" && flutter --no-version-check pub get --offline --enforce-lockfile >"$out/pub.log")
export FIELD_SQL=1
base=$(bash "$R/prepare.sh" "$PWD/$A" "$KIT")
pkg=com.example.convoy_mesh
mkdir "$out/probes"
cp=$(cat "$base/cp")
javac -cp "$cp" -d "$out/probes" "$proof/DnsGenerationProbe.java" docs/outdoor-53/RadioProbe.java
java -cp "$out/probes:$cp" "$pkg.RadioProbe"
java -cp "$out/probes:$cp" "$pkg.DnsGenerationProbe"
startup() {
  local name=$1 dir=$2 expect=$3 rc=0
  bash "$proof/startup.sh" "$dir" "$expect" >"$out/$name.log" 2>&1 || rc=$?
  echo "$name exit=$rc"
  grep -E 'solo=|full cold=|ownerLost env=|before env=|after env=|refusedCreates=|guest=20|tests passed' "$out/$name.log"
  if [[ "$name" == red ]]; then
    test "$rc" = 1
    grep -F 'extra identities on full create' "$out/red.log"
    grep -F 'refusedCreates=2 extraIdentities=2' "$out/red.log" >/dev/null
    grep -F 'Some tests failed' "$out/red.log"
  else
    test "$rc" = 0
    grep -F 'guest=20 approvals=2 receiveFailed=1 linked=0 unchanged=true' "$out/$name.log" >/dev/null
  fi
}
startup baseline "$base" baseline
startup red "$base" fixed
git apply --index "$proof/startup.patch"
git diff --cached --check
test "$(git write-tree)" = "$tree"
echo "Patched tree $tree"
dir=$(bash "$R/prepare.sh" "$PWD/$A" "$KIT")
startup green "$dir" fixed
# Also compile the *unsubstituted* Android archive and bridge. No Gradle/APK.
androidcp="$ANDROID_HOME/platforms/android-36/android.jar:$FLUTTER_ROOT/bin/cache/artifacts/engine/android-x64/flutter.jar:$KIT/androidx-core.jar"
"$KIT/kotlinc/bin/kotlinc" -jvm-target 17 -cp "$androidcp" -d "$out/android" \
  "$K"/{OutingArchive,WifiDirectGroupKey,WifiDirectLabAead,PeerOutingAuthority}.kt \
  "$K"/SharedOuting{Archive,Bridge,Authority,Link,Room,Wire,Replica}.kt
echo "Android SDK compile OK"
export CONVOY_FIXTURE_CP="$(cat "$dir/cp")"
cp="$CONVOY_FIXTURE_CP:$KIT/junit-4.13.2.jar:$KIT/hamcrest-core-1.3.jar"
"$KIT/kotlinc/bin/kotlinc" -jvm-target 17 -Xfriend-paths="$dir/compiled" -cp "$cp" -d "$out/probes" \
  "$U"/{WifiDirectSessionTest,WifiDirectCleanupTest,SharedOutingIntegrationTest}.kt
java -cp "$out/probes:$cp" org.junit.runner.JUnitCore "$pkg".{WifiDirectSessionTest,WifiDirectCleanupTest,SharedOutingIntegrationTest}
cp "$R"/{bank,field_test,upgrade,reentry,recovery,p0_test}.dart "$dir/"
sed -n '/^class _LocationPlatform /,/^class _Harness /{ /^class _Harness /!p; }' "$A/test/location_service_contract_test.dart" >> "$dir/field_test.dart"
test_flutter() (
  cd "$A"
  flutter --no-version-check test --no-pub -r expanded --concurrency=2 "$@"
)
# The diagnostic recorder has a test-only constructor. Keep the fixture under test/.
suite=$(mktemp -d "$PWD/$A/test/b6.XXXXXXXX")
cp "$dir"/{bank,field_test,upgrade,reentry,recovery}.dart "$proof/startup_test.dart" "$suite/"
(cd "$A" && dart analyze lib/main.dart test/shared_outing_start_error_test.dart "$suite/startup_test.dart")
test_flutter test/{shared_outing_start_error,shared_outing_controller,wifi_direct_android_sequence,p9_diagnostics}_test.dart >"$out/flutter.log" 2>&1
tail -1 "$out/flutter.log"
export CASE=p0Wifi BANK_NET=159 FLAGS=11 ORDER=012
export BANK_STATE="$(mktemp -d "$dir/state.XXXXXXXX")"
test_flutter "$dir/p0_test.dart" >"$out/wifi.log" 2>&1
grep -E 'readyAfterDisabled|rawOnly|no new invitation|Stop finished|All tests passed' "$out/wifi.log"
test "$(git write-tree)" = "$tree"
git diff --exit-code
echo "B6 host replay passed. RF_UNVERIFIED"
