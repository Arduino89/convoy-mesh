#!/usr/bin/env bash
# From the PR checkout. Host-only B6-R1, no Gradle or network.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(git rev-parse --show-toplevel)
src=0211d69415c87ea210d38f5401e336541ff8e6f4
b6=e9cd9717161153e1bc342bc262baeaf8a4657fa2
fixed=e2c28d558fc4b507dc2a988e0a390f66050c3140
A=ConvoyMeshApp
R=experiments/wifi_direct_offline_lab/field50
: "${KIT:?field50 Kotlin kit}" "${ANDROID_HOME:?}" "${FLUTTER_ROOT:?}"
export PATH="$FLUTTER_ROOT/bin:$ANDROID_HOME/platform-tools:$PATH"
command -v sqlite3 >/dev/null
out=$(mktemp -d "${TMPDIR:-/tmp}/convoy-r1.XXXXXXXX")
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
git apply --index --check "$here/fix.patch"
(cd "$A" && flutter --no-version-check pub get --offline --enforce-lockfile >"$out/pub.log")
# Reuse only the selectable fallback draw of the P0 fixture.
export FIELD_SQL=1 CASE=p0Rotation FLAGS=11 ORDER=012 BANK_NET=166
export BANK_COPY="$PWD/$A/build/r1-snapshot"
test_flutter() (
  cd "$A"
  flutter --no-version-check test --no-pub -r expanded "$@"
)
prepare() {
  dir=$(bash "$here/prepare.sh")
  suite=$(cat "$dir/suite")
  cp "$here"/{seed_test,controller_test}.dart "$suite/"
  export CONVOY_FIXTURE_CP="$(cat "$dir/cp")"
}
check_one() (
  local phase=$1 action=$2 fault=$3 rc=0
  local log="$out/$phase-$action-$fault.log"
  export ACTION="$action" FAULT="$fault" BANK_STATE="$dir/$phase-$action-$fault"
  cp -R "$BANK_COPY" "$BANK_STATE"
  test_flutter "$suite/controller_test.dart" >"$log" 2>&1 || rc=$?
  echo "$phase action=$action fault=$fault exit=$rc"
  grep -F ' R1 ' "$log" | grep -F 'GATE '
  if [[ "$phase" == red ]]; then
    test "$rc" = 1
    grep -Fq 'R1 visibility and attribution' "$log"
    grep -Fq 'Some tests failed' "$log"
    if [[ "$fault" == full ]]; then
      grep -Fq 'visible=false tagged=false' "$log"
    else
      grep -Fq 'visible=true tagged=true oldGauges=true' "$log"
    fi
  else
    test "$rc" = 0
    grep -Fq 'visible=true tagged=false oldGauges=false' "$log"
    grep -Fq 'All tests passed' "$log"
  fi
)
matrix() {
  for action in resume withdraw; do
    for fault in full read; do check_one "$1" "$action" "$fault"; done
  done
}
prepare
BANK_STATE="$dir/seed" test_flutter "$suite/seed_test.dart" >"$out/seed.log" 2>&1
grep 'seed rows=' "$out/seed.log"
echo "B6 tree $b6"
matrix red
git apply --index "$here/fix.patch"
git diff --cached --check
test "$(git write-tree)" = "$fixed"
echo "R1 tree $fixed"
prepare
(cd "$A" && dart analyze lib/ledger/shared_outing_controller.dart "$suite/controller_test.dart" "$suite/seed_test.dart")
matrix green
# Original B6 controls, no fault armed. No other B6 campaign.
bash "$here/../startup.sh" "$dir" fixed >"$out/startup.log" 2>&1
grep -E 'ownerLost env|before env|after env|extraIdentities=|guest=20|All tests passed' "$out/startup.log"
test_flutter --name 'Stop releases a pending Android connect|Stop cancels pending owner creation|live withdrawal finishes safely with (receipt|stop)|two restored members use the scoped role|P9 traces a completed empty scan|an isolated withdrawal resumes|only an explicit full journal' test/{shared_outing_controller,shared_outing_start_error}_test.dart >"$out/focused.log" 2>&1
grep -F '+8: All tests passed' "$out/focused.log"
git diff --exit-code
test "$(git write-tree)" = "$fixed"
echo 'B6-R1 PASS_SCOPED host'
