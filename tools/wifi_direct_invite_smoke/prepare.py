"""Add emulator controls to an isolated copy of the production Android source."""
from pathlib import Path
import shutil
import sys


def replace_once(path: Path, original: str, replacement: str) -> None:
    source = path.read_text()
    if source.count(original) != 1:
        raise SystemExit(f"Could not locate the smoke insertion point in {path.name}")
    path.write_text(source.replace(original, replacement, 1))


source = Path(sys.argv[1]) / "ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh"
shutil.copyfile(Path(__file__).with_name("ConvoySmoke.kt"), source / "ConvoySmoke.kt")

replace_once(
    source / "MainActivity.kt",
    "        if (!newEngine) return",
    "        registerConvoySmoke(flutterEngine)\n\n        if (!newEngine) return",
)
# Exercise the real activation, detach and FGS cleanup without depending on an
# emulator Wi-Fi Direct group. No other consent/lifecycle checks are substituted.
replace_once(
    source / "ConvoyWifiDirectLabAdapter.kt",
    "                        checkP2pPreflight() != null || p2pSession != null ||",
    "                        p2pSession != null ||",
)
