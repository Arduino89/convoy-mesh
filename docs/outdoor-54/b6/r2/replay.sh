#!/usr/bin/env bash
# Run from the PR checkout. Offline host replay only. Requires R1's cached kit.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(git rev-parse --show-toplevel)
src=0211d69415c87ea210d38f5401e336541ff8e6f4
b6=e9cd9717161153e1bc342bc262baeaf8a4657fa2
r1=e2c28d558fc4b507dc2a988e0a390f66050c3140
r2=a55b39c5b9a2653c34cccf0e0d8fdf2b5c0850a4
A=ConvoyMeshApp
R=experiments/wifi_direct_offline_lab/field50
: "${KIT:?field50 Kotlin kit}" "${ANDROID_HOME:?}" "${FLUTTER_ROOT:?}"
export PATH="$FLUTTER_ROOT/bin:$ANDROID_HOME/platform-tools:$PATH"
command -v sqlite3 >/dev/null
out=$(mktemp -d "${TMPDIR:-/tmp}/convoy-r2.XXXXXXXX")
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
git apply --index "$here/../startup.patch"
test "$(git write-tree)" = "$b6"
git apply --index "$here/../r1/fix.patch"
test "$(git write-tree)" = "$r1"
git apply --index --check "$here/fix.patch"
echo "source=$src B6=$b6 R1=$r1"
(cd "$A" && flutter --no-version-check pub get --offline --enforce-lockfile >"$out/pub.log")
# Same seed, bridge, SQL and deterministic choice of roles as R1.
export FIELD_SQL=1 CASE=p0Rotation FLAGS=11 ORDER=012 BANK_NET=168
export BANK_COPY="$PWD/$A/build/r2-snapshot"
test_flutter() (
  cd "$A"
  flutter --no-version-check test --no-pub -r expanded "$@"
)
dir=$(bash "$here/../r1/prepare.sh")
suite=$(cat "$dir/suite")
cp "$here/../r1"/{seed_test,controller_test}.dart "$here/isolation_test.dart" "$suite/"
export CONVOY_FIXTURE_CP="$(cat "$dir/cp")"
BANK_STATE="$dir/seed" test_flutter "$suite/seed_test.dart" >"$out/seed.log" 2>&1
grep 'seed rows=' "$out/seed.log"
one() (
  local phase=$1 name=$2 rc=0
  local log="$out/$phase-$name.log"
  export R2_CASE="$name" BANK_STATE="$dir/$phase-$name"
  cp -R "$BANK_COPY" "$BANK_STATE"
  test_flutter "$suite/isolation_test.dart" >"$log" 2>&1 || rc=$?
  printf '%s exit=%d ' "$phase" "$rc"
  grep -F " R2 $name timersAt15=" "$log" | sed 's/^.* R2 /R2 /'
  if [[ "$phase" == red ]]; then
    test "$rc" = 1
    grep -Fxq "R2 $name isolation" "$log"
    grep -Fq 'Some tests failed' "$log"
    case "$name" in
      stop) grep -Fq 'timersAt15=1 pulses=1 listening=true' "$log"
            grep -Fq 'tagged=true oldCounts=true' "$log" ;;
      dispose) grep -Fq 'timersAt15=1 pulses=1 listening=true' "$log" ;;
      late-error) grep -Fq 'AerrorEscaped=true Bactive=false' "$log" ;;
      late-success) grep -Fq 'starts=1 stops=1 errors=0 sessions=1' "$log" ;;
      cancel) grep -Fq 'nativeStarts=2 resumable=false' "$log" ;;
      view) grep -Fq 'staleView=true' "$log" ;;
    esac
  else
    test "$rc" = 0
    grep -Fq '+1: All tests passed' "$log"
  fi
)
matrix() {
  for name in stop late-error late-success cancel dispose view; do one "$1" "$name"; done
}
matrix red
git apply --index "$here/fix.patch"
git diff --cached --check
test "$(git write-tree)" = "$r2"
test "$(git diff --cached --name-only "$r1")" = "$A/lib/ledger/shared_outing_controller.dart"
echo "R2=$r2 app=$(git rev-parse "$r2:$A")"
(cd "$A" && dart analyze lib/ledger/shared_outing_controller.dart "$suite"/{isolation,controller,seed}_test.dart)
matrix green
# Same R1 UI, storage and delivery assertions, on the cumulative proposal only.
r1_check() (
  local action=$1 fault=$2
  local log="$out/r1-$action-$fault.log"
  export ACTION="$action" FAULT="$fault" BANK_STATE="$dir/r1-$action-$fault"
  cp -R "$BANK_COPY" "$BANK_STATE"
  test_flutter "$suite/controller_test.dart" >"$log" 2>&1
  echo "R1 action=$action fault=$fault exit=0"
  grep -F ' R1 ' "$log" | grep -F 'GATE ' | sed 's/^.* R1 /R1 /'
  grep -Fq 'visible=true tagged=false oldGauges=false rowsSame=1 pointsSame=1 consentSame=1 addedKeys=0 radio=0 sends=0' "$log"
  grep -Fq '+1: All tests passed' "$log"
)
for action in resume withdraw; do
  for fault in full read; do r1_check "$action" "$fault"; done
done
bash "$here/../startup.sh" "$dir" fixed >"$out/startup.log" 2>&1
grep -E 'ownerLost env|before env|after env|extraIdentities=|guest=20|All tests passed' "$out/startup.log"
test_flutter --name 'Stop releases a pending Android connect|Stop cancels pending owner creation|live withdrawal finishes safely with (receipt|stop)|two restored members use the scoped role|P9 traces a completed empty scan|an isolated withdrawal resumes|hidden maps defer geometry copies' test/shared_outing_controller_test.dart >"$out/focused.log" 2>&1
grep -F '+8: All tests passed' "$out/focused.log"
git diff --exit-code
test "$(git write-tree)" = "$r2"
echo 'B6-R2 PASS_SCOPED host'
