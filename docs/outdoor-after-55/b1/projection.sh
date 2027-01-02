#!/usr/bin/env bash
# Host only. Reuse Phone and Contact from the integration suite in a disposable copy.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
out=$(mktemp -d "${TMPDIR:-/tmp}/projection.XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
ln -s "$PWD/ConvoyMeshApp/android" "$out/android"
ln -s "$PWD/ConvoyMeshApp/.dart_tool" "$out/.dart_tool"
export BANK_STATE=$out/state
fixture=$(FIELD_SQL=0 bash experiments/wifi_direct_offline_lab/field50/prepare.sh "$out" "${KIT:?field50 Kotlin kit}")
classpath="$(cat "$fixture/cp"):$KIT/junit-4.13.2.jar:$KIT/hamcrest-core-1.3.jar"
unit=ConvoyMeshApp/android/app/src/test/kotlin/com/example/convoy_mesh
sed '$d' "$unit/SharedOutingIntegrationTest.kt" > "$out/SharedOutingIntegrationTest.kt"
cat "$here/Projection.kt.in" >> "$out/SharedOutingIntegrationTest.kt"
"$KIT/kotlinc/bin/kotlinc" -jvm-target 17 -cp "$classpath" -Xfriend-paths="$fixture/compiled" -d "$out/extra" "$out/SharedOutingIntegrationTest.kt"
java -cp "$out/extra:$classpath" com.example.convoy_mesh.SharedOutingIntegrationTest
