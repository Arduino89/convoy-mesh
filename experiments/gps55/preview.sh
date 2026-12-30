#!/usr/bin/env bash
# Single disposable API35 guest. Never publish raw diagnostics or the APK.
set -euo pipefail
umask 077
export CANDIDATE_EGRESS_PROBE="$PWD/tools/wifi39_api35_probe.sh"
sha256sum --check candidate-pre-smoke.sha256
timeout 60 bash "$CANDIDATE_EGRESS_PROBE" listeners
timeout 15 adb shell am force-stop com.google.android.googlesdksetup
pkg=com.example.convoy_mesh.outdoor
installed=$(timeout 10 adb shell pm list packages "$pkg")
test -z "$installed"
export OUTDOOR_RELEASE_SMOKE=true EXPECTED_WIFI_POSITION_FLAG=true EXPECTED_SHARED_OUTING=true
export EXPECTED_BUILD_COMMIT="$SOURCE_COMMIT" EXPECTED_OUTDOOR_VERSION=0.7.7-outdoor+55
out=emulator-artifacts
prefix=candidate-source/tools/preview-prefix.sh
# Observe during existing sleeps. Preserve the first verdict, even if a late fix arrives.
sed -n '1,470p' candidate-source/tools/android_smoke.sh | sed '
446a date +%s%3N > "$OUT/tap"
448a (date +%s%3N > "$OUT/t$i"; timeout 4 adb shell dumpsys location > "$OUT/location$i"; capture_diag "sample$i") >/dev/null 2>&1 &
' > "$prefix"
rc=0
timeout --kill-after=15 540 bash "$prefix" "$APK" "$pkg" > "$RUNNER_TEMP/preview.log" 2>&1 || rc=$?
echo "Original prefix exit $rc"
timeout 10 adb shell cmd location is-location-enabled > "$out/enabled" || true
timeout 15 adb shell uiautomator dump /sdcard/after.xml >/dev/null && timeout 10 adb shell cat /sdcard/after.xml > "$out/after" || true
sed -n '222,242p' "$prefix" > "$RUNNER_TEMP/read.sh"
source "$RUNNER_TEMP/read.sh"
PACKAGE=$pkg OUT=$out capture_diag late >/dev/null 2>&1 || true
python3 - "$RUNNER_TEMP/preview.log" <<'PY'
import json, pathlib, sys
def read(name):
    p = pathlib.Path("emulator-artifacts", name)
    return p.read_text(errors="replace") if p.is_file() else ""
log = pathlib.Path(sys.argv[1]).read_text(errors="replace")
print("lab_checks", log.count("PASS:"), "preview_assertion", "Preview did not acquire" in log,
      "enabled", read("enabled").strip()=="true", "fine", "ACCESS_FINE_LOCATION: granted=true" in read("location-permission.txt"),
      "unattached_ui", "Posizione non agganciata" in read("after"), "ui_observed", bool(read("after")),
      "accepted", read("gps-injection.txt").splitlines().count("OK"))
for i in "1234":
    print("injection", i, "ms_since_tap", int(read("t"+i) or 0)-int(read("tap") or 0),
          "location_dump", bool(read("location"+i)), "app_mentions", read("location"+i).count("com.example.convoy_mesh.outdoor"))
for phase in ("nearby-test","sample1","sample2","sample3","sample4","preview","late"):
    rows = [json.loads(x) for x in read("diag-"+phase+".jsonl").splitlines() if x.strip()]
    gps = [r["event"] for r in rows if r["category"]=="gps"]
    fixes = [r["data"] for r in rows if r["category"]=="gps" and r["event"]=="fix"]
    print(phase, "rows",len(rows), {k:gps.count(k) for k in ("position_request","fix","stream_error","stream_start_error","service_status")},
          "fresh",sum(f.get("fresh") is True for f in fixes), "ready",sum(f.get("gps_ready") is True for f in fixes),
          "session_stop",any(r["category"]=="session" and r["event"]=="stop" for r in rows))
PY
exit "$rc"
