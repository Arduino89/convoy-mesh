#!/usr/bin/env bash
# bash jvm.sh /path/to/PR10 /path/to/jars
set -euo pipefail
app="$1/ConvoyMeshApp/android/app/src"
main="$app/main/kotlin/com/example/convoy_mesh"
testsrc="$app/test/kotlin/com/example/convoy_mesh"
cp="$2/junit-4.13.2.jar:$2/hamcrest-core-1.3.jar"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Compile the complete JCA class only. The second class adapts a Flutter method
# channel and is outside this host test. Do not stub any transport or signature.
sed -e '/^import io\.flutter/d' -e '/^internal class WifiDirectInviteKeys/,$d' "$main/WifiDirectGroupKey.kt" > "$tmp/WifiDirectGroupKey.kt"
# Copy only the original in-memory fixtures, separate from the unchanged suites.
{
  sed -n '1,8p' "$testsrc/SharedOutingIntegrationTest.kt"
  echo 'class AstraTest {'
  sed -n '187,262p' "$testsrc/SharedOutingIntegrationTest.kt"
  cat Astra.kt.inc
  echo '}'
} > "$tmp/AstraTest.kt"
kotlinc -classpath "$cp" "$main"/{PeerOutingAuthority,SharedOutingAuthority,SharedOutingReplica,SharedOutingLink,SharedOutingWire,SharedOutingRoom}.kt \
  "$tmp"/*.kt "$testsrc"/{PeerOutingAuthorityTest,SharedOutingIntegrationTest,SharedOutingLoadProbe}.kt -d "$tmp/classes"
if [[ "${ASTRA_LOAD:-0}" == 1 ]]; then
  kotlin -J-Xmx2g -classpath "$tmp/classes:$cp" com.example.convoy_mesh.SharedOutingLoadProbe
  exit
fi
kotlin -classpath "$tmp/classes:$cp" org.junit.runner.JUnitCore \
  com.example.convoy_mesh.{PeerOutingAuthorityTest,SharedOutingIntegrationTest,AstraTest}
