#!/usr/bin/env bash
# Reuse the compiled directories from field50/gate.sh FIELD_SQL=1.
# Arguments: frozen field50 directory + build/field50.* for seed, dist1,
# pre1 and gate1, in that order. Never use a phone database.
set -euo pipefail
umask 077
bench=$(realpath "${1:?field50}")
shift
[[ $# == 4 ]]
builds=()
for d in "$@"; do builds+=("$(realpath "$d")"); done
sha=(b292a7e79a1246bf8bde92a3204d24f366152966 70b32aedc891a67dfd83f768bcec9360deb6869f 8623e5caaa3b08e890757260e8d91f6f2adbd5a3 b910c04ad505c1745f95f52b8f4c51c6eb88af69)
oracle=ddcd27e97df64de720f30832c337f00d4ca39740
check_ref() {
  test "$(git -C "$1" rev-parse HEAD)" = "$2"
  test -z "$(git -C "$1" status --porcelain --untracked-files=normal)"
}
check_all() {
  check_ref "$bench" "$oracle"
  for i in 0 1 2 3; do
    local dir=${builds[i]} app=${builds[i]}/../..
    check_ref "$app" "${sha[i]}"
    cmp -s "$dir/bank.dart" "$bench/bank.dart"
    cmp -s "$dir/Archive.kt" <(bash "$bench/archive-b4.sh" "$app/android/app/src/main/kotlin/com/example/convoy_mesh" |
      sed 's/context.bankSlot/context.javaClass.getField("bankSlot").getInt(context)/')
    [[ $(cat "$dir/cp") == "$dir/compiled:"* ]]
    if [[ $i = 0 ]]; then
      cmp -s "$dir/seed49_test.dart" "$bench/seed49_test.dart"
    else
      cmp -s "$dir/upgrade.dart" "$bench/upgrade.dart"
      cmp -s "$dir/field_test.dart" <(cat "$bench/field_test.dart"
        sed -n '/^class _LocationPlatform /,/^class _Harness /{ /^class _Harness /!p; }' "$app/test/location_service_contract_test.dart")
    fi
  done
}
check_all
private=$(mktemp -d)
trap 'find "$private" -depth -delete' EXIT
export FIELD_SQL=1 BANK_NET=101 FLAGS=11 ORDER=012 BANK_COPY="$private/snapshot"
echo "bench=$oracle cleanStart=1 FIELD_SQL=1 BANK_NET=101 ORDER=012 FLAGS=11"
run_test() {
  local n="$1" file=field_test.dart rc=0 log="$private/raw"
  local d=${builds[n]}
  export CASE="$2" CONVOY_FIXTURE_CP BANK_STATE
  CONVOY_FIXTURE_CP=$(cat "$d/cp")
  BANK_STATE=$(mktemp -d "$private/test.XXXXXXXX")
  echo "source=${sha[n]} CASE=$CASE"
  if [[ $n = 0 ]]; then file=seed49_test.dart
  else
    cp -R "$BANK_COPY-$3/." "$BANK_STATE/"
    diff -qr "$BANK_COPY-$3" "$BANK_STATE" >/dev/null
    echo "snapshot=$3 identical=1"
  fi
  (cd "$d/../.." && flutter --no-version-check test --no-pub -r expanded "$d/$file") >"$log" 2>&1 || rc=$?
  grep -E '^Shell: GATE |^GATE ' "$log"
  echo "flutterExit=$rc"
  if [[ $n = 1 || $n = 2 ]]; then
    [[ $rc = 1 ]]
    grep -q 'admittedRank=2 selectedAdmitted=false sameHint=false active=false' "$log"
    grep -q 'BLOCK latest afterBilateralSAS beforeRadio=1' "$log"
    grep -q 'Bad state: wrong restored membership' "$log"
    echo STOP_REPRODUCED
  else
    [[ $rc = 0 ]]
    grep -q 'All tests passed!' "$log"
    echo "PASS $CASE"
  fi
}
run_test 0 seed49
# X, Stop, Y, Stop, X again, all saved on +49. Reuse that same image.
for n in 1 2 3; do run_test "$n" b4Rejoin again; done
run_test 3 b4Restart next
check_all
echo 'cleanEnd=1'
