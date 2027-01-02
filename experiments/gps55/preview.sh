#!/usr/bin/env bash
# Single disposable API35 guest. Never publish raw diagnostics or the APK.
set -euo pipefail
umask 077
export CANDIDATE_EGRESS_PROBE="$PWD/tools/wifi39_api35_probe.sh"
sha256sum --check candidate-pre-smoke.sha256
timeout 60 bash "$CANDIDATE_EGRESS_PROBE" listeners
# Finish Android startup before installing on a new guest.
timeout 45 adb shell am wait-for-broadcast-idle > "$RUNNER_TEMP/idle-$1.txt"
timeout 15 adb shell pm list packages permissioncontroller | grep -q 'permissioncontroller'
timeout 15 adb shell am force-stop com.google.android.googlesdksetup
pkg=com.example.convoy_mesh.outdoor
installed=$(timeout 10 adb shell pm list packages "$pkg")
test -z "$installed"
export OUTDOOR_RELEASE_SMOKE=true EXPECTED_WIFI_POSITION_FLAG=true EXPECTED_SHARED_OUTING=true
export EXPECTED_BUILD_COMMIT="$SOURCE_COMMIT" EXPECTED_OUTDOOR_VERSION=0.7.7-outdoor+55
out=emulator-artifacts
prefix=candidate-source/tools/preview-prefix.sh
mode=$1
case "$mode" in
  fixed|fixed-lag) smoke=candidate-source/tools/android_smoke.sh ;;
  old-lag) smoke=candidate-source/tools/old-preview.sh ;;
  *) exit 2 ;;
esac
test ! -e "$out"
trap 'if [[ -d "$out" ]]; then mv "$out" "$RUNNER_TEMP/$mode"; fi' EXIT
# Hold the actual map tap in transit only in the two fault-injection arms.
# The APK, the GPS stream, the four console commands and the verdict are untouched.
python3 - "$smoke" "$prefix" "$mode" <<'PY'
import pathlib, sys
source, dest, mode = sys.argv[1:]
s = pathlib.Path(source).read_text()
marker = "# Explicitly start an outing through the real UI."
assert s.count(marker) == 1
s = s.split(marker)[0]
assert "Preview did not acquire a real provider fix" in s
tap = '        timeout 15 adb shell input tap "$x" "$y"'.lstrip()
if mode.endswith("-lag"):
    assert s.count("      " + tap + "\n") == 2
    s = s.replace("      "+tap+"\n",'''      if [[ "$name" == start-preview ]]; then
        (sleep 7 && timeout 15 adb shell input tap "$x" "$y" && touch "$OUT/delivered") >/dev/null 2>&1 &
      else
        timeout 15 adb shell input tap "$x" "$y"
      fi
''',1)
pathlib.Path(dest).write_text(s)
PY
bash -n "$prefix"
rc=0
timeout --kill-after=15 540 bash "$prefix" "$APK" "$pkg" > "$RUNNER_TEMP/preview.log" 2>&1 || rc=$?
echo "$mode prefix exit $rc"
timeout 10 adb shell cmd location is-location-enabled > "$out/enabled" || true
timeout 15 adb shell uiautomator dump /sdcard/after.xml >/dev/null && timeout 10 adb shell cat /sdcard/after.xml > "$out/after" || true
python3 - "$RUNNER_TEMP/preview.log" <<'PY'
import json, pathlib, sys
def read(name):
    p = pathlib.Path("emulator-artifacts", name)
    return p.read_text(errors="replace") if p.is_file() else ""
log = pathlib.Path(sys.argv[1]).read_text(errors="replace")
import re
print("checkpoints", {p:bool(read(p)) for p in ("install.txt","ui-location-first-run.xml","location-permission.txt","ui-test-log-version.xml","ui-start-preview.xml")})
print("taps",read("readiness.txt").count("TAP:"),"failed_lines", [int(n) for n in re.findall(r"Smoke failed at line (\d{1,4}):", log)], "permission_timeout", "Location permission request not shown" in log, "permission_overlay", "permissioncontroller" in read("after"), "setup_overlay","googlesdksetup" in read("after"), "app_ui","com.example.convoy_mesh.outdoor" in read("after"))
print("lab_checks", log.count("PASS:"), "preview_assertion", "Preview did not acquire" in log,
      "enabled", read("enabled").strip()=="true", "fine", "ACCESS_FINE_LOCATION: granted=true" in read("location-permission.txt"),
      "unattached_ui", "Posizione non agganciata" in read("after"), "ui_observed", bool(read("after")),
      "accepted", read("gps-injection.txt").splitlines().count("OK"))
for line in log.splitlines():
    if re.fullmatch(r"(Preview before injection: )?requests=\d+ fixes=\d+ fresh=\d+ ready=\d+ acquiring=\d+ errors=\d+",line):
        print(line)
for phase in ("nearby-test","preview"):
    rows = [json.loads(x) for x in read("diag-"+phase+".jsonl").splitlines() if x.strip()]
    gps = [r["event"] for r in rows if r["category"]=="gps"]
    fixes = [r["data"] for r in rows if r["category"]=="gps" and r["event"]=="fix"]
    print(phase, "rows",len(rows), {k:gps.count(k) for k in ("position_request","fix","stream_error","stream_start_error","service_status")},
          "fresh",sum(f.get("fresh") is True for f in fixes), "ready",sum(f.get("gps_ready") is True for f in fixes),
          "session_stop",any(r["category"]=="session" and r["event"]=="stop" for r in rows))
PY
if [[ "$mode" == *-lag ]]; then test -f "$out/delivered"; fi
if [[ "$mode" == old-lag && "$rc" != 0 ]]; then
  test "$rc" = 1
  grep -Fxq 'AssertionError: Preview did not acquire a real provider fix' "$RUNNER_TEMP/preview.log"
  echo 'Observed original fresh assertion failure under delayed tap'
else
  test "$rc" = 0
fi
