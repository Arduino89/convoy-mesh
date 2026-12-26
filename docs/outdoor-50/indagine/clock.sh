#!/usr/bin/env bash
# Require a clean, disposable worktree. Only an ignored build/ file is generated.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd)
cd "${1:?isolated repo}/ConvoyMeshApp"
test -z "$(git status --porcelain -- .)"
case "$(git rev-parse HEAD:ConvoyMeshApp)" in
  5ff1eea85c5828705d207cb6b431520218428397) profile=B5 ;;
  1628cc197c5138e867b4135e8f39b8d7af6035d9) profile=P ;;
  60e2f275422bb55cc3fb5969191e7a401f944032) profile=V ;;
  *) exit 2 ;;
esac
flutter --no-version-check pub get --offline --enforce-lockfile >/dev/null
mkdir -p build
tmp=$(mktemp -d "$PWD/build/clock.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
base=test/shared_outing_controller_test.dart
sed '/^void main() {/,$d' "$base" > "$tmp/clock_test.dart"
cat "$here/Clock.dart.in" >> "$tmp/clock_test.dart"
echo "CASE $profile"
flutter --no-version-check test --no-pub -r expanded "$tmp/clock_test.dart"
rc=0
flutter --no-version-check test --no-pub -r expanded "$base" \
  --name 'healthy pair in a trio|trio lease expires|roster growth|two members keep' || rc=$?
echo "originalExit=$rc"
test -z "$(git status --porcelain -- .)"
exit "$rc"
