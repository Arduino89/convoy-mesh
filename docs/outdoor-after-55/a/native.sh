#!/usr/bin/env bash
# Host type check with real Android and Flutter APIs. No Gradle packaging.
set -euo pipefail
out=$1
kit=${KIT:?field50 Kotlin kit}
native=${NATIVE:?field50 pinned dependencies}
src=ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh
unit=ConvoyMeshApp/android/app/src/test/kotlin/com/example/convoy_mesh
manifest=experiments/wifi_direct_offline_lab/field50/strumenti.sha256
sed -n '2,4p' "$manifest" | (cd "$kit";sha256sum --check)
tail -3 "$manifest"| (cd "$native";sha256sum --check)
mkdir -p "$out"
out=$(cd "$out";pwd)
droid="$ANDROID_HOME/platforms/android-36/android.jar"
engine="$FLUTTER_ROOT/bin/cache/artifacts/engine/android-x64/flutter.jar"
deps="$droid:$engine:$kit/androidx-core.jar:$native/okhttp-4.12.0.jar:$native/okio-jvm-3.6.0.jar:$native/lifecycle-common-2.7.0.jar"
echo 'package com.example.convoy_mesh
object R { object mipmap { const val ic_launcher = 1 } }' > "$out/R.kt"
export JAVA_OPTS="-XX:TieredStopAtLevel=1 -XX:ActiveProcessorCount=2"
compiler=("$kit/kotlinc/bin/kotlinc" -J-Xmx2200m -jvm-target 17)
"${compiler[@]}" -cp "$deps" -d "$out/main" "$out/R.kt" "$src"/*.kt
find "$out/main" -name '*.class' -printf '%s\n'|awk '{n+=$1}END{print NR,"main class files",n,"bytes"}'
if [[ ${2:-suite} == compile ]]; then exit 0; fi
cp="$out/main:$kit/kotlinc/lib/kotlin-stdlib.jar:$deps:$kit/junit-4.13.2.jar:$kit/hamcrest-core-1.3.jar"
"${compiler[@]}" -cp "$cp" -Xfriend-paths="$out/main" -d "$out/tests" "$unit"/*.kt
cases=()
for file in "$unit/"*Test.kt; do
  base=${file##*/}
  cases+=("com.example.convoy_mesh.${base%.kt}")
done
java -Xmx2g -cp "$out/tests:$cp" org.junit.runner.JUnitCore "${cases[@]}"
