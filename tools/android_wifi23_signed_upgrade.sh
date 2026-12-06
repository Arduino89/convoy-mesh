#!/usr/bin/env bash
set -euo pipefail
base=${1:?signed +22 path required}
candidate=${2:?signed +23 path required}
base_version=${3:-22}
candidate_version=${4:-23}
[[ "$base_version" =~ ^[0-9]+$ && "$candidate_version" =~ ^[0-9]+$ && "$candidate_version" -gt "$base_version" ]]
PACKAGE=com.example.convoy_mesh.outdoor
mkdir -p evidence
collect() {
  adb logcat -d > evidence/logcat.txt 2>&1 || true
  adb shell dumpsys package "$PACKAGE" > evidence/package-final.txt 2>&1 || true
  adb shell dumpsys activity activities > evidence/activity-final.txt 2>&1 || true
}
trap collect EXIT
assert_version() {
  adb shell dumpsys package "$PACKAGE" > "evidence/package-$1.txt"
  grep -Fq "versionCode=$1 " "evidence/package-$1.txt"
}
read_candidate_data() {
  if [[ "${UPGRADE_RELEASE_CANDIDATE:-}" == true ]]; then
    adb exec-out cat "/data/user/0/$PACKAGE/$1"
  else
    adb exec-out run-as "$PACKAGE" cat "$1"
  fi
}
if [[ "${UPGRADE_RELEASE_CANDIDATE:-}" == true ]]; then
  adb root
  timeout 30 adb wait-for-device
  test "$(adb shell id -u | tr -d '\r')" = 0
fi
adb install "$base" | tee "evidence/install-$base_version.txt"
grep -Fq Success "evidence/install-$base_version.txt"
assert_version "$base_version"
for p in ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION BLUETOOTH_SCAN BLUETOOTH_CONNECT BLUETOOTH_ADVERTISE POST_NOTIFICATIONS; do
  adb shell pm grant "$PACKAGE" "android.permission.$p"
done
# Deliberately seed private synthetic preferences: the previous cold-start
# +19 identity-bootstrap test timed out. This tests Android's in-place
# persistence, NOT the cold-start identity contract; keep that HOLD.
cat > evidence/prefs-before.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<map>
  <long name="flutter.my_id" value="4242" />
  <string name="flutter.my_name">SyntheticWiFiUpgrade</string>
</map>
XML
printf 'CONVOY_SYNTHETIC_UPGRADE_MARKER\n' > evidence/marker-before.txt
adb shell "run-as $PACKAGE mkdir -p shared_prefs files/convoy-diagnostics"
adb shell "run-as $PACKAGE sh -c 'cat > shared_prefs/FlutterSharedPreferences.xml'" < evidence/prefs-before.xml
adb shell "run-as $PACKAGE sh -c 'cat > files/convoy-diagnostics/upgrade-proof.txt'" < evidence/marker-before.txt
adb exec-out run-as "$PACKAGE" cat shared_prefs/FlutterSharedPreferences.xml > evidence/prefs-base.xml
adb exec-out run-as "$PACKAGE" cat files/convoy-diagnostics/upgrade-proof.txt > evidence/marker-base.txt
cmp evidence/prefs-before.xml evidence/prefs-base.xml
cmp evidence/marker-before.txt evidence/marker-base.txt
assert_version "$base_version"
if [[ "${EXPECTED_PRIVATE_DIAGNOSTICS:-}" == true ]]; then
  # The real build token is present. Deny IPv4 and IPv6 egress for the app
  # UID before its first launch, even if Android still reports valid Internet.
  adb root >/dev/null
  timeout 30 adb wait-for-device
  app_uid=$(adb shell cmd package list packages -U "$PACKAGE" | tr -d '\r' |
    awk -v package="package:$PACKAGE" '$1 == package {sub(/^uid:/, "", $2); print $2}')
  [[ "$app_uid" =~ ^[0-9]+$ && "$app_uid" -ge 10000 ]]
  if [[ -n "${UPGRADE_EGRESS_PROBE:-}" ]]; then
    bash "$UPGRADE_EGRESS_PROBE" reachable "$PACKAGE" "$app_uid"
  fi
  for firewall in iptables ip6tables; do
    adb shell "$firewall" -w -I OUTPUT 1 -m owner --uid-owner "$app_uid" -j REJECT
    adb shell "$firewall" -w -C OUTPUT -m owner --uid-owner "$app_uid" -j REJECT
  done
  if [[ -n "${UPGRADE_EGRESS_PROBE:-}" ]]; then
    bash "$UPGRADE_EGRESS_PROBE" blocked-before "$PACKAGE" "$app_uid"
  fi
  diag=files/convoy-diagnostics/beta-v2
  adb shell "run-as $PACKAGE mkdir -p $diag"
  printf '%s' '11111111-1111-4111-8111-111111111111' |
    adb shell "run-as $PACKAGE sh -c 'cat > $diag/installation'"
  printf '%s\n' '{"generation":"22222222-2222-4222-8222-222222222222","tester":"synthetic-upgrade","upload":false,"started_utc":"2026-01-01T00:00:00Z"}' > evidence/local-consent-before.json
  adb shell "run-as $PACKAGE sh -c 'cat > $diag/consent.json'" < evidence/local-consent-before.json
fi
adb install -r "$candidate" | tee "evidence/install-$candidate_version.txt"
grep -Fq Success "evidence/install-$candidate_version.txt"
assert_version "$candidate_version"
read_candidate_data shared_prefs/FlutterSharedPreferences.xml > evidence/prefs-candidate.xml
read_candidate_data files/convoy-diagnostics/upgrade-proof.txt > evidence/marker-candidate.txt
cmp evidence/prefs-base.xml evidence/prefs-candidate.xml
cmp evidence/marker-base.txt evidence/marker-candidate.txt
for p in ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION BLUETOOTH_SCAN BLUETOOTH_CONNECT BLUETOOTH_ADVERTISE POST_NOTIFICATIONS; do
  grep -Fq "android.permission.$p: granted=true" "evidence/package-$base_version.txt"
  grep -Fq "android.permission.$p: granted=true" "evidence/package-$candidate_version.txt"
done
if [[ "${EXPECTED_PRIVATE_DIAGNOSTICS:-}" == true ]]; then
  adb shell cmd package list packages -U "$PACKAGE" | tr -d '\r' |
    grep -Fxq "package:$PACKAGE uid:$app_uid"
fi
adb shell am start -n "$PACKAGE/com.example.convoy_mesh.MainActivity" | tee evidence/launch-candidate.txt
for i in $(seq 1 30); do
  if adb shell pidof "$PACKAGE" | grep -q '[0-9]'; then break; fi
  sleep 2
done
adb shell pidof "$PACKAGE" | grep -q '[0-9]'
sleep 5
adb shell pidof "$PACKAGE" | grep -q '[0-9]'
if [[ "${EXPECTED_WIFI_POSITION_FLAG:-}" == true ]]; then
  dump_upgrade_ui() {
    timeout 15 adb shell uiautomator dump /sdcard/convoy-upgrade-flag.xml >/dev/null &&
      timeout 15 adb shell cat /sdcard/convoy-upgrade-flag.xml > evidence/wifi-position-flag.xml
  }
  for attempt in {1..5}; do
    if dump_upgrade_ui; then
      point=$(python3 - evidence/wifi-position-flag.xml <<'PYTHON'
import re
import sys
import xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1])
except ET.ParseError:
    raise SystemExit(0)
for node in root.iter('node'):
    text = node.get('text', '')
    desc = node.get('content-desc', '')
    if text == 'Test log' or desc.splitlines()[:1] == ['Test log']:
        bounds = re.fullmatch(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', node.get('bounds', ''))
        if bounds:
            left, top, right, bottom = map(int, bounds.groups())
            print((left + right) // 2, (top + bottom) // 2)
            break
PYTHON
)
      if [[ -n "$point" ]]; then
        read -r x y <<< "$point"
        timeout 15 adb shell input tap "$x" "$y"
        break
      fi
    fi
    sleep 1
  done
  for attempt in {1..5}; do
    if dump_upgrade_ui && grep -Fq 'Apri gruppo Wi-Fi Direct con GPS' evidence/wifi-position-flag.xml; then
      break
    fi
    sleep 1
  done
  grep -Fq 'Apri gruppo Wi-Fi Direct con GPS' evidence/wifi-position-flag.xml
  printf '%s\n' 'GPS_POSITION_FLAG=true' | tee evidence/wifi-position-flag.txt
fi
if [[ "${EXPECTED_PRIVATE_DIAGNOSTICS:-}" == true ]]; then
  for attempt in {1..12}; do
    if dump_upgrade_ui && grep -Fq 'Consenso attivo solo per la raccolta locale' evidence/wifi-position-flag.xml; then
      break
    fi
    # Test log is scrollable and the diagnostic card is below the LAB header.
    read -r width height < <(adb shell wm size | tail -1 | awk -F '[ x]+' '{print $(NF-1),$NF}')
    adb shell input swipe "$((width / 2))" "$((height * 3 / 4))" "$((width / 2))" "$((height / 3))" 350
  done
  grep -Fq 'Consenso attivo solo per la raccolta locale' evidence/wifi-position-flag.xml
  read_candidate_data "$diag/consent.json" > evidence/local-consent-after.json
  cmp evidence/local-consent-before.json evidence/local-consent-after.json
  for firewall in iptables ip6tables; do
    adb shell "$firewall" -w -C OUTPUT -m owner --uid-owner "$app_uid" -j REJECT
  done
  if [[ -n "${UPGRADE_EGRESS_PROBE:-}" ]]; then
    bash "$UPGRADE_EGRESS_PROBE" blocked-after "$PACKAGE" "$app_uid"
  fi
  printf '%s\n' 'PRIVATE_DIAGNOSTICS=cloud_available_local_consent_preserved_egress_denied' > evidence/private-diagnostics.txt
fi
if adb install -r "$base" > evidence/downgrade.txt 2>&1; then
  echo "::error::Downgrade incorrectly accepted"; exit 1
fi
grep -Fq INSTALL_FAILED_VERSION_DOWNGRADE evidence/downgrade.txt
echo "PASS: signed +$base_version to signed +$candidate_version in-place, synthetic preferences/diagnostics and permissions preserved, app launches, downgrade rejected." | tee evidence/result.txt
