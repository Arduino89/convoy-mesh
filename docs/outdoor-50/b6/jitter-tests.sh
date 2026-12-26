#!/usr/bin/env bash
# Run the B6 controller cases against known retry draws. Change the
# random source only in a temporary copy of the test harness.
set -euo pipefail
umask 077
cd "${1:?app worktree}/ConvoyMeshApp"
flutter --no-version-check pub get --offline --enforce-lockfile >/dev/null
mkdir -p build
tmp=$(mktemp -d "$PWD/build/jitter.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
python3 -B - test/shared_outing_controller_test.dart "$tmp/jitter_test.dart" <<'PY'
from pathlib import Path
import sys
s = Path(sys.argv[1]).read_text()
assert s.count('void main() {')==1
start = 'class _HostFirst extends SharedOutingRetry {'
assert s.count(start)==1
s = s.replace(start,start + '\n  _HostFirst() : super(Random(retrySeed));')
s = s.replace('void main() {', '''late int retrySeed;
void main() {
  for (final seed in [1,3,2,4,5,7,9,13,22,42,63,137,313,997,2026,99991]) {
    group('jitter $seed', () {
      setUp(() { retrySeed = seed; });
      register();
    });
  }
}
void register() {''')
Path(sys.argv[2]).write_text(s)
PY
flutter --no-version-check test --no-pub -r expanded "$tmp/jitter_test.dart" --plain-name 'B6 '
