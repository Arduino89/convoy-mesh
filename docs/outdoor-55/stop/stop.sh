#!/usr/bin/env bash
# From the +55 source root. Reuse field50 compiled against SDK 36. No device or APK.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
out=$(mktemp -d "${TMPDIR:-/tmp}/stop55.XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
ln -s "$PWD/ConvoyMeshApp/android" "$out/android"
ln -s "$PWD/ConvoyMeshApp/.dart_tool" "$out/.dart_tool"
fixture=$(FIELD_SQL=0 bash experiments/wifi_direct_offline_lab/field50/prepare.sh "$out" "${KIT:?field50 Kotlin kit}")
classpath=$(cat "$fixture/cp")
javac -cp "$classpath" -d "$out" "$here/StopProbe.java"
java -cp "$out:$classpath" com.example.convoy_mesh.StopProbe
