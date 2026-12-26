#!/usr/bin/env bash
# Use the checkout's exact native source, unchanged. Add two host tests in a copy.
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd)
kit=$(realpath "${1:?Kotlin kit}")
cpdir=$(realpath "${2:?folder with lifecycle/OkHttp/Okio jars}")
test -z "$(git rev-parse --show-prefix)"
pin=${3:-70038abd4cf1da7b899f02537418e6ef52e3128d}
source=ConvoyMeshApp/android/app/src
git diff --exit-code 76ecaf5cc7ed58c3612811914e38c251345975d8 "$pin" -- "$source/main/kotlin/com/example/convoy_mesh/SharedOutingLink.kt"
dir=$(mktemp -d)
trap 'rm -rf -- "$dir"' EXIT
git archive "$pin" "$source/main/kotlin" "$source/test/kotlin" | tar -xf - -C "$dir"
file="$dir/$source/test/kotlin/com/example/convoy_mesh/SharedOutingIntegrationTest.kt"
python3 - "$file" "$here/p9-boundary.kt.in" "$here/revoke.kt.in" <<'PY'
from pathlib import Path
import sys
src, extra, other = map(Path, sys.argv[1:])
text = src.read_text()
where = '    @Test fun stationarySupportIsLiveOnlyAcrossPulsesAndReconnection()'
assert text.count(where)==1
src.write_text(text.replace(where,'    '+extra.read_text().lstrip()+'    '+other.read_text()+'\n'+where))
PY
cp "$cpdir"/{lifecycle-common-2.7.0.jar,okhttp-4.12.0.jar,okio-jvm-3.6.0.jar} "$dir/"
bash "$here/native.sh" "$dir/ConvoyMeshApp" "$kit" "$dir"
