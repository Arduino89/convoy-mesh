#!/usr/bin/env bash
# Use exact app trees in disposable worktrees. Never modify previous evidence.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd)
cd "${1:?app worktree}/ConvoyMeshApp"
test -z "$(git status --porcelain -- .)"
tree=$(git rev-parse HEAD:ConvoyMeshApp)
flutter --no-version-check pub get --offline --enforce-lockfile >/dev/null
mkdir -p build
tmp=$(mktemp -d "$PWD/build/replay.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
base=test/shared_outing_controller_test.dart
sed '/^void main() {/,$d' "$base" >"$tmp/duty_test.dart"
cat "$here/Duty.dart.in" >>"$tmp/duty_test.dart"
echo "appTree=$tree"
flutter --no-version-check test --no-pub -r expanded "$tmp/duty_test.dart"
test -z "$(git status --porcelain -- .)"
test "$(git rev-parse HEAD:ConvoyMeshApp)" = "$tree"
