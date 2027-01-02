#!/bin/bash
set -euo pipefail
umask 077
lock="$(dirname "$(realpath "$0")")/lab-tools.sha256"
mkdir -m700 "$LAB_TOOLS"
cd "$LAB_TOOLS"
fetch() {
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 "$1" -o "$2"
    grep -F "  $2" "$lock" | sha256sum -c -
}
for path in org/jetbrains/kotlin/{kotlin-compiler-embeddable,kotlin-stdlib,kotlin-script-runtime}/2.1.20 org/jetbrains/kotlin/kotlin-reflect/1.6.10 org/jetbrains/intellij/deps/trove4j/1.0.20200330 org/jetbrains/kotlinx/kotlinx-coroutines-core-jvm/1.8.0 org/jetbrains/annotations/13.0 junit/junit/4.13.2 org/hamcrest/hamcrest-core/1.3; do
 name=$(basename $(dirname $path))-$(basename $path).jar
 fetch "https://repo.maven.apache.org/maven2/$path/$name" "$name"
done
fetch https://dl.google.com/android/repository/platform-35_r02.zip p.zip
fetch https://dl.google.com/android/repository/build-tools_r35_linux.zip b.zip
unzip -p p.zip '*/android.jar' >android.jar
unzip -q b.zip
fetch https://dl.google.com/dl/android/maven2/com/android/tools/r8/8.7.18/r8-8.7.18.jar android-15/r8.jar
sha256sum -c "$lock"
