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
apply eu.patch "$eu"
git diff --cached --check
echo "source=$src app=$(git rev-parse "$eu:$A")"
git diff --cached --name-only "$p1"
(cd "$A" && flutter --no-version-check pub get --offline --enforce-lockfile >"$out/pub.log")
export FIELD_SQL=1 CASE=p0Rotation FLAGS=11 ORDER=012 BANK_NET=170
export BANK_COPY="$PWD/$A/build/p1-snapshot"
dir=$(bash "$here/../r1/prepare.sh")
suite=$(cat "$dir/suite")
export CONVOY_FIXTURE_CP="$(cat "$dir/cp")"
# Original, unmodified Android doubles with the local probe off.
mkdir "$out/probes"
javac -cp "$CONVOY_FIXTURE_CP" -d "$out/probes" "$here/../DnsGenerationProbe.java" docs/outdoor-53/RadioProbe.java
for name in DnsGenerationProbe RadioProbe; do
  java -cp "$out/probes:$CONVOY_FIXTURE_CP" "com.example.convoy_mesh.$name"
done
bash "$here/../dns-p1/probe.sh" "$dir/cp" "$here/.."
cp "$here/../r1"/{seed_test,controller_test}.dart "$here/../r2/isolation_test.dart" "$here/../dns-p1"/{p1,path}_test.dart "$here"/{eu,eu_pair}_test.dart "$suite/"
(cd "$A" && dart analyze lib/{ledger/shared_outing_controller,pages/diagnostic_page,services/beta_diagnostics,services/p9_diagnostics,services/p1_receipt,wifi_direct_lab/wifi_direct_lab_transport}.dart "$suite"/{p1,path,eu,eu_pair}_test.dart)
run() (
  local log="$out/$1.log"
  echo "test=$1"
  shift
  cd "$A"
  flutter --no-version-check test --no-pub -r expanded "$@" >"$log" 2>&1
  grep -F 'All tests passed' "$log"
)
run private "$suite/p1_test.dart" test/{outdoor53_diagnostics,p9_diagnostics,diagnostic_page}_test.dart
BANK_STATE="$dir/paired" run paired "$suite/path_test.dart"
grep -F ' P1 SAS=1' "$out/paired.log"
# Existing +54 stamps only in this offline fixture. No token, cloud flags or APK.
stamps=(--dart-define="BUILD_COMMIT=$src" --dart-define='CONVOY_APP_VERSION=0.7.7-outdoor+54')
EU_SYNTHETIC="$dir/fixture.json" run eu "${stamps[@]}" "$suite/eu_test.dart"
grep -Fq '+9: All tests passed' "$out/eu.log"
python3 -B "$here/verify.py" "$src" 0.7.7-outdoor+54 "$(printf 'a%.0s' {1..64})" <"$dir/fixture.json"
python3 -B "$here/test_verify.py" "$dir/fixture.json"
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
test "$(git write-tree)" = "$eu"
echo 'B6-DNS-P1-EU PASS_SCOPED host'
