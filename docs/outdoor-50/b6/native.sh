#!/usr/bin/env bash
# Host type-check for all Kotlin and JUnit tests. No Android build.
set -euo pipefail
app=${1:?path to ConvoyMeshApp}
kit=${2:?Kotlin compiler, androidx-core, JUnit, Hamcrest}
native=${3:?output directory with okhttp-4.12.0.jar and okio-jvm-3.6.0.jar}
cd "$app"
app=$PWD
cd "$native"
dest=$(mktemp -d "$PWD/native.XXXXXXXX")
droid="$ANDROID_HOME/platforms/android-36/android.jar"
engine="$FLUTTER_ROOT/bin/cache/artifacts/engine/android-x64/flutter.jar"
deps="$droid:$engine:$kit/androidx-core.jar:$kit/junit-4.13.2.jar:$kit/hamcrest-core-1.3.jar:$PWD/okhttp-4.12.0.jar:$PWD/okio-jvm-3.6.0.jar:$PWD/lifecycle-common-2.7.0.jar"
cd "$app/android"
src=app/src/main/kotlin/com/example/convoy_mesh
unit=app/src/test/kotlin/com/example/convoy_mesh
echo 'package com.example.convoy_mesh
object R { object mipmap { const val ic_launcher = 1 } }' > "$dest/R.kt"
echo "Checking $(find "$src" "$unit" -name '*.kt' |wc -l) Kotlin files"
"$kit/kotlinc/bin/kotlinc" -J-Xmx2800m -jvm-target 17 -cp "$deps" -d "$dest/compiled" "$dest/R.kt" "$src"/*.kt "$unit"/*.kt
cp="$dest/compiled:$kit/kotlinc/lib/kotlin-stdlib.jar:$deps"
echo "$cp" > "$native/cp"
cases=()
for file in "$unit/"*Test.kt; do
  base=${file##*/}
  cases+=("com.example.convoy_mesh.${base%.kt}")
done
printf 'Testing %s\n' "${cases[@]}"
java -Xmx2200m -cp "$cp" org.junit.runner.JUnitCore "${cases[@]}"
