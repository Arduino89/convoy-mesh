#!/usr/bin/env bash
# Run from this directory. Use an existing Kotlin 2.1.20 toolchain.
set -eu
src=../../../ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
lib=${FLUTTER_EMBEDDING:?Set FLUTTER_EMBEDDING to flutter_embedding_debug.jar}
kotlinc -classpath "$lib" "$src"/{PeerOutingAuthority,WifiDirectGroupKey,SharedOutingAuthority,SharedOutingReplica,SharedOutingLink,SharedOutingWire}.kt Routed.kt -d "$out"
kotlin -classpath "$out:$lib" com.example.convoy_mesh.RoutedKt
