#!/usr/bin/env bash
# Host JVM only. No Android execution, real keys, networking or Gradle.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd -- "${1:?isolated repo at 76ecaf5}" && pwd)
kit=$(cd -- "${2:?field50 Kotlin kit with JUnit 4.13.2 and Hamcrest 1.3}" && pwd)
cd "$repo"
test "$(git rev-parse HEAD:ConvoyMeshApp)" = 5ff1eea85c5828705d207cb6b431520218428397
test -z "$(git status --porcelain -- ConvoyMeshApp)"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
base=ConvoyMeshApp/android/app/src
pkg=kotlin/com/example/convoy_mesh
k=$base/main/$pkg
t=$base/test/$pkg/SharedOutingIntegrationTest.kt
# Obtain only the alternative Room, without altering the tested checkout.
# Change its class name to co-load old and proposed endpoints in one JVM.
room="$k/SharedOutingRoom.kt"
proof=e7309866af1aab87a4e9237ecf829f9542e22877
git show "$proof:docs/outdoor-50/b5/proposta.patch" >"$tmp/proposal"
mkdir -p "$tmp/$k"
cp "$room" "$tmp/$room"
(cd "$tmp" && git apply --include="$room" proposal)
sed 's/SharedOutingRoom/ProposalRoom/g' "$tmp/$room" >"$tmp/ProposalRoom.kt"
# Reuse the stock fixture in a separate class. No test method is replaced.
{
  sed -n '1,/^class SharedOutingIntegrationTest {/p' "$t" | sed 's/^class SharedOutingIntegrationTest {/class Study {/'
  sed -n '/^    private class Journal /,/^    @Test fun detachedMembers/{ /^    @Test/!p; }' "$t"
  cat "$here/Study.kt.in"
} > "$tmp/Study.kt"
cp="$ANDROID_HOME/platforms/android-36/android.jar:$FLUTTER_ROOT/bin/cache/artifacts/engine/android-x64/flutter.jar:$kit/junit-4.13.2.jar:$kit/hamcrest-core-1.3.jar"
"$kit/kotlinc/bin/kotlinc" -jvm-target 17 -cp "$cp" -d "$tmp/out" \
  "$k"/SharedOuting{Authority,Link,Room,Wire,Replica}.kt \
  "$k"/{WifiDirectGroupKey,PeerOutingAuthority}.kt "$t" "$tmp/Study.kt" "$tmp/ProposalRoom.kt"
java -Xmx768m -cp "$tmp/out:$kit/kotlinc/lib/kotlin-stdlib.jar:$cp" com.example.convoy_mesh.StudyKt
