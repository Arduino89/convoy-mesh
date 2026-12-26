#!/usr/bin/env bash
# No network, Gradle build, device or application signing. Use only a
# disposable local build/ directory in each checkout. Never read a real DB.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
app=$(cd "${1:?ConvoyMeshApp}" && pwd)
old=$(cd "${2:?ConvoyMeshApp at b292a7e}" && pwd)
kit=$(cd "${3:?Kotlin kit}" && pwd)
shift 3
source_sha=${SOURCE_SHA:-$(git -C "$app" rev-parse HEAD)}
bench_sha=$(git -C "$here" rev-parse HEAD)
export BANK_NET=${BANK_NET:-50}
[[ $BANK_NET =~ ^[1-9][0-9]{0,2}$ && $BANK_NET -le 254 ]]
check_checkout() {
  local state
  state=$(git -C "$1" status --porcelain --untracked-files=normal) || return 1
  [[ -z "$state" && "$(git -C "$1" rev-parse HEAD)" == "$2" ]]
}
check_inputs() {
  check_checkout "$old" b292a7e79a1246bf8bde92a3204d24f366152966 &&
    check_checkout "$app" "$source_sha" &&
    check_checkout "$here" "$bench_sha"
}
check_inputs || { echo 'STOP dirty or unexpected checkout' >&2; exit 2; }
for dir in "$old" "$app"; do
  (cd "$dir" && flutter --no-version-check pub get --offline --enforce-lockfile >/dev/null)
done
current=$(bash "$here/prepare.sh" "$app" "$kit")
previous=$(bash "$here/prepare.sh" "$old" "$kit")
cp "$here"/{bank.dart,seed49_test.dart} "$previous/"
cp "$here"/{bank.dart,field_test.dart,upgrade.dart,reentry.dart,recovery.dart} "$current/"
# Reuse the production test doubles on the current checkout only.
sed -n '/^class _LocationPlatform /,/^class _Harness /{ /^class _Harness /!p; }' \
  "$app/test/location_service_contract_test.dart" >> "$current/field_test.dart"
(cd "$app" && dart analyze "$current/bank.dart" "$current/field_test.dart" "$current/upgrade.dart" "$current/reentry.dart" "$current/recovery.dart")
(cd "$old" && dart analyze "$previous/bank.dart" "$previous/seed49_test.dart")
# Raw fixture state has synthetic keys. Keep only the redacted summary.
private=$(mktemp -d "$current/local.XXXXXXXX")
export BANK_COPY="$private/snapshot"
summary="$current/summary.txt"
finish() {
  local rc=$?
  trap - EXIT
  find "$private" -depth -delete
  check_inputs || { echo 'STOP changed checkout' >> "$summary"; rc=2; }
  if [[ ${FIELD_SQL:-0} == 1 && $rc != 2 ]]; then echo 'cleanEnd=1' | tee -a "$summary"; fi
  echo "gateExit=$rc" | tee -a "$summary"
  (cd "$current" && sha256sum summary.txt | tee summary.sha256)
  exit "$rc"
}
trap finish EXIT
echo "Local summary $summary"
echo "source=$source_sha bench=$bench_sha clean=1 net=$BANK_NET" | tee "$summary"
if [[ ${FIELD_SQL:-0} == 1 ]]; then
  echo "seed=$(git -C "$old" rev-parse HEAD) FIELD_SQL=1 sqlite=$(sqlite3 -version | cut -d' ' -f1)" | tee -a "$summary"
fi
invoke() {
  local where=$1 which=$2 file=$3 rc=0 log="$private/run.log"
  export CONVOY_FIXTURE_CP="$(cat "$which/cp")"
  export BANK_STATE
  BANK_STATE=$(mktemp -d "$private/state.XXXXXXXX")
  local suffix=none
  case "$CASE" in
    upgrade*|b4New|b4Lag|b4Resume) suffix='' ;;
    b4Left) suffix=-left ;;
    b4Rejoin|b4Refuse) suffix=-other ;;
    b4Interrupted) suffix=-interrupted ;;
    b4Again) suffix=-again ;;
    b4Done) suffix=-done ;;
    b4Limit*) suffix=-full ;;
    b4Restart) suffix=-next ;;
  esac
  if [[ "$suffix" != none ]]; then cp -R "$BANK_COPY$suffix/." "$BANK_STATE/"; fi
  echo "CASE=$CASE ORDER=$ORDER FLAGS=$FLAGS flutter --no-version-check test --no-pub -r expanded $file" | tee -a "$summary"
  (cd "$where" && flutter --no-version-check test --no-pub -r expanded "$which/$file") >"$log" 2>&1 || rc=$?
  grep -E '^Shell: GATE |^GATE ' "$log" | tee -a "$summary" || true
  echo "flutterExit=$rc" | tee -a "$summary"
  if [[ $CASE == missing || $CASE == stale ]]; then
    local expected='AC: sample'
    if [[ $CASE == stale ]]; then expected='AC: stale'; fi
    if [[ $rc == 1 ]] && grep -F 'BLOCK moved' "$log" | grep -Fq "$expected" &&
        grep -Fq 'Bad state: timeout moved' "$log"; then
      echo "CONTROL_REJECTED $CASE" | tee -a "$summary"
      return
    fi
  elif [[ $rc == 0 ]] && grep -Fq 'All tests passed!' "$log"; then
    echo "PASS $CASE $ORDER $FLAGS" | tee -a "$summary"
    return
  fi
  echo "STOP $CASE $ORDER $FLAGS rc=$rc" | tee -a "$summary"
  exit 1
}
export CASE=seed49 ORDER=012 FLAGS=11
invoke "$old" "$previous" seed49_test.dart
# Never parallelise fixtures on the same addresses and TCP port.
if (($# == 0)); then
  set -- missing stale clean upgrade upgradeNew host:201:5 client:012:11 clientFirst:120:1 \
    reject:201:1 expiry:120:11 compete noLive consent dark loss founder transfer revoke withdraw afterStop collision \
    b1Client b1Owner b1Code b1Close b1Add b1WaitOwner b1WaitClient b1Ack b1Late b1Remove b1Throw b1Stall \
    b2Early b2BusyHost b2BusyDial:201:5 b2Clean:120:1 b2Return:210:11 \
    b2Cycle:102:11 b2Fence:021:5 b2Founder:201:1 b2Four:021:11 b2Cycle:021:11 \
    b3Pulse:012:1 b3History:021:5 b3History:201:11 b3Return:120:11 b3Mixed:102:1 b3Receive:021:1 \
    b3Cold:210:1 b3Open:201:5 b3Pan:012:1 b3Gps:102:11
fi
for spec in "$@"; do
  IFS=: read -r CASE ORDER FLAGS <<<"$spec"
  ORDER=${ORDER:-012}
  FLAGS=${FLAGS:-11}
  case "$CASE" in
    missing|stale|upgrade|upgradeNew|noLive|consent|dark|collision) [[ $ORDER == 012 && $FLAGS == 11 ]] ;;
    b1Client|b1Owner|b1Code|b1Close|b1Add|b1WaitOwner|b1WaitClient|b1Ack|b1Late|b1Remove|b1Throw|b1Stall) [[ $ORDER == 012 && $FLAGS == 11 ]] ;;
    clean|host|client|clientFirst|reject|expiry|compete|loss|founder|transfer|revoke|withdraw|afterStop) ;;
    b2Early|b2BusyHost|b2BusyDial|b2Clean|b2Return|b2Cycle|b2Fence|b2Founder|b2Four) ;;
    b3Pulse|b3Cold|b3Open|b3Pan|b3Gps|b3History|b3Mixed|b3Receive|b3Return) ;;
    b4New|b4NewClean|b4Lag|b4LagClean|b4Done) [[ $FIELD_SQL == 1 && $ORDER =~ ^(012|102)$ && $FLAGS == 11 ]] ;;
    b4Rejoin|b4Refuse|b4Left|b4Interrupted|b4Resume|b4Restart|b4Again|b4LimitGuest) [[ $FIELD_SQL == 1 && $ORDER == 012 && $FLAGS == 11 ]] ;;
    b4LimitOwner) [[ $FIELD_SQL == 1 && $ORDER == 102 && $FLAGS == 11 ]] ;;
    b6Back)
      [[ ${FIELD_SQL:-0} == 1 && $FLAGS == 11 ]]
      export B6_ROLE=${B6_ROLE:-successor} B6_SEED=${B6_SEED:-3}
      export B6_BACK_MS=${B6_BACK_MS:-10000} B6_LAG_MS=${B6_LAG_MS:-7000}
      export B6_AFTER_SCAN=${B6_AFTER_SCAN:-0} B6_MISS=${B6_MISS:-0}
      [[ $B6_ROLE =~ ^(successor|scanner)$ && $B6_SEED =~ ^[1-9][0-9]{0,5}$ ]]
      [[ $B6_BACK_MS =~ ^(0|[1-9][0-9]{0,5})$ && $B6_BACK_MS -le 350000 ]]
      [[ $B6_LAG_MS =~ ^(0|[1-9][0-9]{0,4})$ && $B6_LAG_MS -le 30000 ]]
      [[ $B6_AFTER_SCAN =~ ^[0-5]$ && $B6_MISS =~ ^[01]$ ]]
      [[ $B6_AFTER_SCAN == 0 || $B6_BACK_MS == 0 ]]
      export B5_RX_MS=60
      ;;
    b5Field|b5Fast|b5Short|b5Keep|b5Owner|b5Flip|b5Gap|b5First|b5Fin|b5Expiry|b5Repeat|b5Cleanup|b5Edge|b5EdgeOwner|b5Read|b5ReadOwner|b5ReadStall|b5ReadLimit)
      [[ ${FIELD_SQL:-0} == 1 ]]
      export B5_LEAD_MS=${B5_LEAD_MS:-820} B5_RX_MS=${B5_RX_MS:-60}
      [[ $B5_LEAD_MS =~ ^[1-9][0-9]{1,3}$ && $B5_LEAD_MS -lt 5000 && $B5_RX_MS =~ ^([1-9][0-9]?|0)$ ]]
      ;;
    *) echo "Unknown scenario" >&2; exit 2 ;;
  esac
  [[ $ORDER =~ ^(012|021|102|120|201|210)$ && $FLAGS =~ ^(1|5|11)$ ]]
  invoke "$app" "$current" field_test.dart
done
echo 'Requested bench cases complete. RF_UNVERIFIED. Independent review required.' | tee -a "$summary"
