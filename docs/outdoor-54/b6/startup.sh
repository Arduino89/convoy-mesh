#!/usr/bin/env bash
# From clean +54 root with offline lockfile resolution and field50 SQL bench.
# Usage: bash startup.sh "$dir" baseline|fixed  # dir from FIELD_SQL=1 bash .../prepare.sh
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
R=experiments/wifi_direct_offline_lab/field50
A=ConvoyMeshApp
export FIELD_SQL=1 CASE=b4LimitGuest BANK_NET=158 ORDER=012 FLAGS=11
src=${1:?field50 SQL fixture}
export EXPECT=${2:?baseline or fixed}
[[ $EXPECT == baseline || $EXPECT == fixed ]]
grep -q 'SELECT count(\*) FROM outings' "$src/Archive.kt"
dir=$(mktemp -d "$PWD/$A/build/start54.XXXXXXXX")
trap 'rm -rf -- "$dir"' EXIT
export BANK_STATE="$dir/phones"
cp "$R"/{bank,field_test,upgrade,reentry,recovery}.dart "$here/startup_test.dart" "$dir/"
sed -n '/^class _LocationPlatform /,/^class _Harness /{ /^class _Harness /!p; }' "$A/test/location_service_contract_test.dart" >> "$dir/field_test.dart"
# Owner availability is a constructor-supplied predicate. Use slot 1 as
# negative control without changing the app or the other fixture slots.
sed 's/new SharedOutingBridge(c,()->true)/new SharedOutingBridge(c,()->i!=1)/' "$R/TcpRig.java" >"$dir/TcpRig.java"
cp=$(cat "$src/cp")
javac -cp "$cp" -d "$dir" "$dir/TcpRig.java"
export CONVOY_FIXTURE_CP="$dir:$cp"
cd "$A"
flutter --no-version-check test --no-pub -r expanded "$dir/startup_test.dart"
