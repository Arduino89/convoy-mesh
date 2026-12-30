#!/usr/bin/env bash
# From the PR checkout. Host only, R1 SDK caches and offline deps, no APK.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(git rev-parse --show-toplevel)
src=0211d69415c87ea210d38f5401e336541ff8e6f4
r2=a55b39c5b9a2653c34cccf0e0d8fdf2b5c0850a4
p1=6e116051a78f4e45085e2466c67e880dc120ecc7
eu=dacdce248371300dd751ab635c95f6f43e6ad25b
closed=4a2e42e9c89414073e5344fa1a5a32084789aabd
mode=${1:-green}
[[ $mode == red || $mode == green ]]
A=ConvoyMeshApp
R=experiments/wifi_direct_offline_lab/field50
: "${KIT:?field50 Kotlin kit}" "${ANDROID_HOME:?}" "${FLUTTER_ROOT:?}"
export PATH="$FLUTTER_ROOT/bin:$PATH"
command -v sqlite3 >/dev/null
out=$(mktemp -d "${TMPDIR:-/tmp}/convoy-dns.XXXXXXXX")
echo "Local logs $out"
git worktree add --quiet --detach "$out/replay" "$src"
cleanup() {
  cd "$repo"
  git worktree remove --force "$out/replay"
}
trap cleanup EXIT
cd "$out/replay"
test "$(git rev-parse HEAD^{tree})" = 2ede813f8284ded231a8ce859e401f5e227212ae
sed -n '2p' "$R/strumenti.sha256" | (cd "$KIT" && sha256sum -c -)
apply() {
  git apply --index "$here/$1"
  test "$(git write-tree)" = "$2"
  echo "$1 tree=$2"
}
apply ../startup.patch e9cd9717161153e1bc342bc262baeaf8a4657fa2
apply ../r1/fix.patch e2c28d558fc4b507dc2a988e0a390f66050c3140
apply ../r2/fix.patch "$r2"
apply ../dns-p1/local.patch "$p1"
apply ../dns-eu/eu.patch "$eu"
target=$eu
if [[ $mode == green ]]; then
  apply closure.patch "$closed"
  target=$closed
fi
git diff --cached --check
echo "source=$src app=$(git rev-parse "$target:$A")"
git diff --cached --name-only "$eu"
(cd "$A" && flutter --no-version-check pub get --offline --enforce-lockfile >"$out/pub.log")
export FIELD_SQL=1 CASE=p0Rotation FLAGS=11 ORDER=012 BANK_NET=176
export BANK_COPY="$PWD/$A/build/p1-snapshot"
dir=$(bash "$here/../r1/prepare.sh")
suite=$(cat "$dir/suite")
export CONVOY_FIXTURE_CP="$(cat "$dir/cp")"
stamps=(--dart-define="BUILD_COMMIT=$src" --dart-define='CONVOY_APP_VERSION=0.7.7-outdoor+54')
cp "$here/../dns-eu"/{eu,eu_pair}_test.dart "$here"/{preflight_gate,lifetime,retention}_test.dart "$suite/"
mkdir "$out/probes"
javac -cp "$CONVOY_FIXTURE_CP" -d "$out/probes" "$here/LifetimeProbe.java"
native() {
  java -cp "$out/probes:$CONVOY_FIXTURE_CP" com.example.convoy_mesh.LifetimeProbe
}
if [[ $mode == red ]]; then
  red() (
    local label=$1 expected=$2 log="$out/$1.log"
    cd "$A"
    if BANK_STATE="$dir/$label" flutter --no-version-check test --no-pub -r expanded "${stamps[@]}" "$suite/${label}_test.dart" >"$log" 2>&1; then
      exit 1
    fi
    test "$(grep -cF '[E]' "$log")" = "$expected"
    grep -F '[E]' "$log"
  )
  if native >"$out/native" 2>&1; then exit 1; fi
  grep -F 'P1_NATIVE deadlineExclusive=false retained=true pendingFrozen=false' "$out/native"
  grep -F 'P1_NATIVE stableAfterFinal=false' "$out/native"
  red lifetime 10
  red retention 5
  red preflight_gate 2
  echo 'Prior EU failures reproduced'
  exit 0
fi
native
# Check the actual archive against SDK 36 in addition to the host SQLite bindings.
"$KIT/kotlinc/bin/kotlinc" -jvm-target 17 -Xfriend-paths="$dir/compiled" \
  -cp "$ANDROID_HOME/platforms/android-36/android.jar:$dir/compiled" \
  -d "$dir/preflight-sdk" "$A/android/app/src/main/kotlin/com/example/convoy_mesh/SharedOutingArchive.kt"
echo "Android SDK 36 archive compiled"
# Original, unmodified Android doubles with the local probe off.
javac -cp "$CONVOY_FIXTURE_CP" -d "$out/probes" "$here/../DnsGenerationProbe.java" docs/outdoor-53/RadioProbe.java
for name in DnsGenerationProbe RadioProbe; do
  java -cp "$out/probes:$CONVOY_FIXTURE_CP" "com.example.convoy_mesh.$name"
done
bash "$here/../dns-p1/probe.sh" "$dir/cp" "$here/.."
cp "$here/../r1"/{seed_test,controller_test}.dart "$here/../r2/isolation_test.dart" "$here/../dns-p1"/{p1,path}_test.dart "$here/preflight_test.dart" "$suite/"
(cd "$A" && dart analyze lib/{ledger/shared_outing_controller,pages/diagnostic_page,services/beta_diagnostics,services/p9_diagnostics,services/p1_receipt,wifi_direct_lab/wifi_direct_lab_transport}.dart "$suite"/{p1,path,eu,eu_pair,preflight,preflight_gate,retention,lifetime}_test.dart)
run() (
  local log="$out/$1.log"
  echo "test=$1"
  shift
  cd "$A"
  flutter --no-version-check test --no-pub -r expanded "$@" >"$log" 2>&1
  grep -F 'All tests passed' "$log"
)
run private "$suite/p1_test.dart" test/{outdoor53_diagnostics,p9_diagnostics,diagnostic_page,beta_diagnostics,beta_diagnostic_http}_test.dart
BANK_STATE="$dir/paired" run paired "$suite/path_test.dart"
grep -F ' P1 SAS=1' "$out/paired.log"
# Separate synthetic storage per fixture. No real token, cloud flags or APK.
run closure "${stamps[@]}" "$suite/lifetime_test.dart" "$suite/retention_test.dart"
grep -Fq '+19: All tests passed' "$out/closure.log"
BANK_STATE="$dir/preflight-gate" run preflight-gate "${stamps[@]}" "$suite/preflight_gate_test.dart"
BANK_STATE="$dir/preflight" run preflight "${stamps[@]}" "$suite/preflight_test.dart"
grep -F ' PREFLIGHT PASS ' "$out/preflight.log"
EU_SYNTHETIC="$dir/fixture.json" run eu "${stamps[@]}" "$suite/eu_test.dart"
grep -Fq '+9: All tests passed' "$out/eu.log"
python3 -B "$here/../dns-eu/verify.py" "$src" 0.7.7-outdoor+54 "$(printf 'a%.0s' {1..64})" <"$dir/fixture.json"
python3 -B "$here/../dns-eu/test_verify.py" "$dir/fixture.json"
python3 -IB "$here/test_readback.py" "$dir/fixture.json" --baseline
python3 -IB "$here/test_readback.py" "$dir/fixture.json"
BANK_STATE="$dir/eupair" run eu-pair "${stamps[@]}" "$suite/eu_pair_test.dart"
grep -F ' EU_PAIR SAS=1' "$out/eu-pair.log"
# Same R1 seed and role draw. Only the green controls on the final tree.
BANK_STATE="$dir/seed" run seed "$suite/seed_test.dart"
grep 'seed rows=' "$out/seed.log"
for name in stop late-error late-success cancel dispose view; do
  cp -R "$BANK_COPY" "$dir/$name"
  R2_CASE="$name" BANK_STATE="$dir/$name" run "$name" "$suite/isolation_test.dart"
  grep -F " R2 $name timersAt15=" "$out/$name.log"
done
for action in resume withdraw; do
  for fault in full read; do
    name="$action-$fault"
    cp -R "$BANK_COPY" "$dir/$name"
    ACTION="$action" FAULT="$fault" BANK_STATE="$dir/$name" run "$name" "$suite/controller_test.dart"
    grep -F ' R1 ' "$out/$name.log" | grep -F 'GATE '
  done
done
bash "$here/../startup.sh" "$dir" fixed >"$out/startup.log" 2>&1
grep -E 'ownerLost env|before env|after env|extraIdentities=|guest=20|All tests passed' "$out/startup.log"
run focused --name 'Stop releases a pending Android connect|Stop cancels pending owner creation|live withdrawal finishes safely with (receipt|stop)|two restored members use the scoped role|P9 traces a completed empty scan|an isolated withdrawal resumes|hidden maps defer geometry copies' test/shared_outing_controller_test.dart
grep -Fq '+8: All tests passed' "$out/focused.log"
git diff --exit-code
test "$(git write-tree)" = "$closed"
echo 'B6-DNS-P1-EU-CLOSURE PASS_SCOPED host'
