#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
d=${LAB_TOOLS:?provide isolated Kotlin compiler, JUnit and Android tools directory}
tools="$d/android-15"
out=$(mktemp -d "$d/aware.XXXXXXXX")
echo "$out"
export TMPDIR="$out"
set +x
token=${CONVOY_LAB_POSTHOG_TOKEN:-}
if [[ ${1:-} == --test ]]; then
    token=""
else
    for binding in CONVOY_LAB_POSTHOG_TOKEN CONVOY_EU_330212_TOKEN_SHA256; do
        [[ -n ${!binding:-} ]] || { echo "Missing $binding" >&2; exit 1; }
    done
    [[ "$token" =~ ^phc_[a-zA-Z0-9_-]+$ ]]
    [[ $(printf %s "$token" | sha256sum | cut -d' ' -f1) == "${CONVOY_EU_330212_TOKEN_SHA256:?}" ]]
fi
printf 'package lab.convoy.aware\nobject Source { const val sha = "%s"; const val token = "%s" }\n' "$(git rev-parse HEAD)" "$token" > "$out/Source.kt"
unset token CONVOY_LAB_POSTHOG_TOKEN
trap 'rm -f "$out/Source.kt"' EXIT
compile() {
    java -Djava.io.tmpdir="$out" -cp "$d/*" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect "$@"
}
unset CONVOY_EU_330212_TOKEN_SHA256
stdlib="$d/kotlin-stdlib-2.1.20.jar"
compile -cp "$d/android.jar:$stdlib" -d "$out/classes" AwareProbe.kt Cloud.kt Diagnostics.kt Field.kt Viewport.kt "$out/Source.kt"
compile -cp "$out/classes:$stdlib:$d/junit-4.13.2.jar" -d "$out/tests" LabTest.kt
java -cp "$out/tests:$out/classes:$stdlib:$d/junit-4.13.2.jar:$d/hamcrest-core-1.3.jar" org.junit.runner.JUnitCore lab.convoy.aware.LabTest
if [[ ${1:-} == --test ]]; then trap 'rm -f "$out/Source.kt" "$out/base.apk" "$out/unsigned.apk"' EXIT; fi
"$tools/aapt2" link -I "$d/android.jar" --manifest AndroidManifest.xml -o "$out/base.apk"
cd "$out"
(cd classes && zip -qr ../app.jar .)
java -cp "$tools/r8.jar" com.android.tools.r8.D8 --min-api 31 --lib "$d/android.jar" --output . app.jar "$stdlib"
zip -q base.apk classes.dex
"$tools/zipalign" -f -p 4 base.apk unsigned.apk
"$tools/aapt2" dump badging unsigned.apk | grep -E '^(package|minSdkVersion|targetSdkVersion|application:|launchable-activity)'
