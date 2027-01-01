#!/usr/bin/env bash
# Identical widget assertion before and after the map change, without traffic.
set -euo pipefail
umask 077
export FLUTTER_SUPPRESS_ANALYTICS=true
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
out=$(mktemp -d "${TMPDIR:-/tmp}/private-map.XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
b1=bb5fb09d8230fcd8e393830900fc1a5f47334b7b
b3=be266cc32d920e586efa0e5477b1a44b0530f6cd
for ref in "$b1" "$b3"; do
  mkdir "$out/$ref"
  git archive "$ref" ConvoyMeshApp | tar -xf - -C "$out/$ref"
  (
    cd "$out/$ref/ConvoyMeshApp"
    cp "$here/private_switch_test.dart" test/
    flutter --no-version-check pub get --offline --enforce-lockfile >"$out/pub" 2>&1
    code=0
    flutter --no-version-check test --no-pub -r expanded test/private_switch_test.dart >"$out/log" 2>&1 || code=$?
    if [[ $ref == "$b1" ]];then
      test "$code" = 1
      grep -Fq "Actual: 'disabled'" "$out/log"
      grep -Fq "Actual: 'absent'" "$out/log"
      test "$(grep -cF ' [E]' "$out/log")" = 2
      echo 'B1 RED 2/2. Private switch disabled in classic, absent in Outdoor'
    else
      test "$code" = 0
      grep -Fq '+2: All tests passed!' "$out/log"
      echo 'B3 GREEN 2/2. Both private switches OFF and enabled'
    fi
  )
done
