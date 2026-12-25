#!/usr/bin/env bash
# Run in a checkout with the Flutter lockfile already resolved offline.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
app=${1:?ConvoyMeshApp}
kit=${2:?Kotlin kit}
cd "$app"
test -f .dart_tool/package_config.json
mkdir -p build
work=$(mktemp -d "$PWD/build/field50.XXXXXXXX")
droid="$ANDROID_HOME/platforms/android-36/android.jar"
engine="$FLUTTER_ROOT/bin/cache/artifacts/engine/android-x64/flutter.jar"
src=android/app/src/main/kotlin/com/example/convoy_mesh
mapfile -d '' -t stack < <(find "$here/fake" -type f -name '*.java' -print0)
javac -cp "$droid:$engine" -d "$work/stack" "${stack[@]}"
cpbase="$work/stack:$droid:$engine:$kit/androidx-core.jar"
if [[ ${FIELD_SQL:-0} == 1 ]]; then
  bash "$here/archive-b4.sh" "$src" >"$work/Archive.kt"
else
cat "$here/Store.kt.in" >"$work/Archive.kt"
sed -n '/^    private fun encodeState/,$p' "$src/SharedOutingArchive.kt" >>"$work/Archive.kt"
fi
# Compile the actual adapter against the Android SDK, not the runtime stand-ins.
sed -i 's/context.bankSlot/context.javaClass.getField("bankSlot").getInt(context)/' "$work/Archive.kt"
"$kit/kotlinc/bin/kotlinc" -jvm-target 17 -cp "$droid:$engine:$kit/androidx-core.jar" -d "$work/compiled" \
  "$work/Archive.kt" "$here/Owners.kt" \
  "$src"/{ConvoyWifiDirectLabAdapter,WifiDirectSession,WifiDirectCleanup,WifiDirectGroupKey,WifiDirectLabAead,PeerOutingAuthority}.kt \
  "$src"/SharedOuting{Bridge,Authority,Link,Room,Wire,Replica}.kt
cp="$work/compiled:$kit/kotlinc/lib/kotlin-stdlib.jar:$cpbase"
javac -cp "$cp" -d "$work/stack" "$here/TcpRig.java"
printf "%s\n" "$cp" >"$work/cp"
echo "$work"
