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
[[ "$(git -C "$old" rev-parse HEAD)" == b292a7e79a1246bf8bde92a3204d24f366152966 ]]
git -C "$old" diff --quiet HEAD -- .
for dir in "$old" "$app"; do
  (cd "$dir" && flutter --no-version-check pub get --offline --enforce-lockfile >/dev/null)
done
current=$(bash "$here/prepare.sh" "$app" "$kit")
previous=$(bash "$here/prepare.sh" "$old" "$kit")
cp "$here"/{bank.dart,seed49_test.dart} "$previous/"
cp "$here"/{bank.dart,field_test.dart} "$current/"
(cd "$app" && dart analyze "$current/bank.dart" "$current/field_test.dart")
(cd "$old" && dart analyze "$previous/bank.dart" "$previous/seed49_test.dart")
# Raw fixture state has synthetic keys. Keep only the redacted summary.
private=$(mktemp -d "$current/local.XXXXXXXX")
trap 'find "$private" -depth -delete' EXIT
export BANK_COPY="$private/snapshot"
summary="$current/summary.txt"
echo "Local summary $summary"
git -C "$app" rev-parse HEAD | tee "$summary"
invoke() {
  local where=$1 which=$2 file=$3 rc=0 log="$private/run.log"
  export CONVOY_FIXTURE_CP="$(cat "$which/cp")"
  export BANK_STATE
  BANK_STATE=$(mktemp -d "$private/state.XXXXXXXX")
  if [[ $CASE = upgrade* ]]; then cp -R "$BANK_COPY/." "$BANK_STATE/"; fi
  (cd "$where" && flutter --no-version-check test --no-pub -r expanded "$which/$file") >"$log" 2>&1 || rc=$?
  grep -E '^Shell: GATE |^GATE ' "$log" | tee -a "$summary" || true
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
    reject:201:1 expiry:120:11 compete noLive consent dark loss founder transfer revoke withdraw afterStop collision
fi
for spec in "$@"; do
  IFS=: read -r CASE ORDER FLAGS <<<"$spec"
  ORDER=${ORDER:-012}
  FLAGS=${FLAGS:-11}
  case "$CASE" in
    missing|stale|upgrade|upgradeNew|noLive|consent|dark|collision) [[ $ORDER == 012 && $FLAGS == 11 ]] ;;
    clean|host|client|clientFirst|reject|expiry|compete|loss|founder|transfer|revoke|withdraw|afterStop) ;;
    *) echo "Unknown scenario" >&2; exit 2 ;;
  esac
  [[ $ORDER =~ ^(012|021|102|120|201|210)$ && $FLAGS =~ ^(1|5|11)$ ]]
  invoke "$app" "$current" field_test.dart
done
echo 'Requested bench cases complete. RF_UNVERIFIED. Independent review required.' | tee -a "$summary"
