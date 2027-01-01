#!/usr/bin/env bash
set -euo pipefail
base=${1:?signed +22 path required}
candidate=${2:?signed +23 path required}
base_version=${3:-22}
candidate_version=${4:-23}
[[ "$base_version" =~ ^[0-9]+$ && "$candidate_version" =~ ^[0-9]+$ && "$candidate_version" -gt "$base_version" ]]
PACKAGE=com.example.convoy_mesh.outdoor
release_baseline=${UPGRADE_RELEASE_BASELINE:-false}
private_p9=false
if [[ "$base_version:$candidate_version" == 41:42 ]]; then private_p9=true; fi
cloud_off=$private_p9
shared_outing=$private_p9
if [[ "${EXPECTED_CLOUD_OFF:-false}" == true ]]; then cloud_off=true; fi
if [[ "${EXPECTED_SHARED_OUTING:-}" == true ]]; then shared_outing=true; fi
if [[ "${EXPECTED_SHARED_OUTING:-}" == false ]]; then shared_outing=false; fi
if [[ "$release_baseline" == true ]]; then
  [[ "$base_version:$candidate_version" == 40:41 || "$private_p9" == true || ( "$candidate_version" -ge 44 && "$base_version" -ge 43 && "$shared_outing" == true && "${EXPECTED_CLOUD_OFF:-}" == false ) || ( "$base_version" -ge 41 && "$cloud_off" == true ) ]]
  test "${UPGRADE_RELEASE_CANDIDATE:-}:${EXPECTED_PRIVATE_DIAGNOSTICS:-}:${EXPECTED_WIFI_POSITION_FLAG:-}" = true:true:true
  test "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" = 35
  qemu=$(adb shell getprop ro.kernel.qemu | tr -d '\r')
  if [[ "$qemu" != 1 ]]; then qemu=$(adb shell getprop ro.boot.qemu | tr -d '\r'); fi
  test "$qemu" = 1
fi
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
baseline_data="/data/user/0/$PACKAGE"
package_uid() {
  adb shell cmd package list packages -U "$PACKAGE" | tr -d '\r' |
    awk -v package="package:$PACKAGE" '$1 == package {sub(/^uid:/, "", $2); print $2}'
}
write_baseline_data() {
  local path=$1 input=$2
  if [[ "$release_baseline" == true ]]; then
    adb shell "cat > '$baseline_data/$path' && chown '$app_uid:$app_uid' '$baseline_data/$path' && chmod 600 '$baseline_data/$path'" < "$input"
  else
    adb shell "run-as $PACKAGE sh -c 'cat > $path'" < "$input"
  fi
}
read_baseline_data() {
  if [[ "$release_baseline" == true ]]; then
    adb exec-out cat "$baseline_data/$1"
  else
    adb exec-out run-as "$PACKAGE" cat "$1"
  fi
}
mkdir_baseline_data() {
  if [[ "$release_baseline" == true ]]; then
    local path
    for path in "$@"; do
      adb shell "mkdir -p '$baseline_data/$path' && chown '$app_uid:$app_uid' '$baseline_data/$path' && chmod 700 '$baseline_data/$path'"
    done
  else
    adb shell run-as "$PACKAGE" mkdir -p "$@"
  fi
}
release_data_error() {
  printf 'Release seed %s (%s): expected %s, observed %s\n' "$@" >&2
  exit 1
}
release_data_context() {
  adb shell ls -Zd "$1" | awk 'NR == 1 {print $1}'
}
assert_release_seed_metadata() {
  local path=$1 mode=$2 expected_context=$3 metadata context
  local expected_metadata="$app_uid:$app_uid:$mode"
  metadata=$(adb shell stat -c '%u:%g:%a' "$baseline_data/$path" | tr -d '\r') ||
    release_data_error stat "$path" "$expected_metadata" "stat failed"
  [[ "$metadata" == "$expected_metadata" ]] ||
    release_data_error stat "$path" "$expected_metadata" "${metadata:-empty}"
  context=$(release_data_context "$baseline_data/$path") ||
    release_data_error label "$path" "$expected_context" "ls -Zd failed"
  [[ "$context" == "$expected_context" ]] ||
    release_data_error label "$path" "$expected_context" "${context:-empty}"
}
if [[ "${UPGRADE_RELEASE_CANDIDATE:-}" == true ]]; then
  adb root
  timeout 30 adb wait-for-device
  test "$(adb shell id -u | tr -d '\r')" = 0
fi
if [[ "$release_baseline" == true ]]; then
  installed=$(adb shell pm list packages "$PACKAGE" | tr -d '\r')
  if grep -Fxq "package:$PACKAGE" <<< "$installed"; then
    echo 'The Release upgrade test requires a clean emulator' >&2
    exit 1
  fi
fi
adb install "$base" | tee "evidence/install-$base_version.txt"
grep -Fq Success "evidence/install-$base_version.txt"
assert_version "$base_version"
if [[ "$release_baseline" == true ]]; then
  app_uid=$(package_uid)
  [[ "$app_uid" =~ ^[0-9]+$ && "$app_uid" -ge 10000 ]]
  test "$(adb shell stat -c '%u:%g' "$baseline_data" | tr -d '\r')" = "$app_uid:$app_uid"
fi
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
mkdir_baseline_data shared_prefs files files/convoy-diagnostics
write_baseline_data shared_prefs/FlutterSharedPreferences.xml evidence/prefs-before.xml
write_baseline_data files/convoy-diagnostics/upgrade-proof.txt evidence/marker-before.txt
read_baseline_data shared_prefs/FlutterSharedPreferences.xml > evidence/prefs-base.xml
read_baseline_data files/convoy-diagnostics/upgrade-proof.txt > evidence/marker-base.txt
cmp evidence/prefs-before.xml evidence/prefs-base.xml
cmp evidence/marker-before.txt evidence/marker-base.txt
assert_version "$base_version"
if [[ "${EXPECTED_PRIVATE_DIAGNOSTICS:-}" == true ]]; then
  # Deny IPv4 and IPv6 egress for the app UID before its first launch,
  # even if Android still reports valid Internet.
  adb root >/dev/null
  timeout 30 adb wait-for-device
  test_uid=$(package_uid)
  test "${app_uid:-$test_uid}" = "$test_uid"
  app_uid=$test_uid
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
  mkdir_baseline_data "$diag"
  printf '%s' '11111111-1111-4111-8111-111111111111' > evidence/installation-before.txt
  write_baseline_data "$diag/installation" evidence/installation-before.txt
  printf '%s\n' '{"generation":"22222222-2222-4222-8222-222222222222","tester":"synthetic-upgrade","upload":false,"started_utc":"2026-01-01T00:00:00Z"}' > evidence/local-consent-before.json
  write_baseline_data "$diag/consent.json" evidence/local-consent-before.json
  if [[ "$release_baseline" == true ]]; then
    # Android's recursive restorecon skips descendants of app data without -D.
    adb shell restorecon -DRF "$baseline_data/shared_prefs" "$baseline_data/files" ||
      release_data_error restorecon "shared_prefs and files" success "nonzero adb status"
    data_context=$(release_data_context "$baseline_data") ||
      release_data_error label "package directory" "app_data_file context" "ls -Zd failed"
    [[ "$data_context" == u:object_r:app_data_file:* ]] ||
      release_data_error label "package directory" "u:object_r:app_data_file:*" "${data_context:-empty}"
    for path in shared_prefs files files/convoy-diagnostics "$diag"; do
      assert_release_seed_metadata "$path" 700 "$data_context"
    done
    for path in shared_prefs/FlutterSharedPreferences.xml files/convoy-diagnostics/upgrade-proof.txt \
        "$diag/installation" "$diag/consent.json"; do
      assert_release_seed_metadata "$path" 600 "$data_context"
    done
    read_baseline_data "$diag/consent.json" | cmp -s - evidence/local-consent-before.json ||
      release_data_error read "$diag/consent.json" "exact synthetic local consent" "unreadable or different bytes"
  fi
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
  # Through +55 the old button indicated the positions define. Later
  # builds expose the private diagnostics tile under that define instead.
  flag_label='Apri gruppo Wi-Fi Direct con GPS'
  if (( candidate_version > 55 )); then
    flag_label='Diagnostica privata gruppo Wi-Fi'
  fi
  for attempt in {1..5}; do
    if dump_upgrade_ui && grep -Fq "$flag_label" evidence/wifi-position-flag.xml; then
      break
    fi
    sleep 1
  done
  grep -Fq "$flag_label" evidence/wifi-position-flag.xml
  if (( candidate_version > 55 )) && {
    grep -Eq 'Apri gruppo Wi-Fi Direct con GPS|Wi-Fi Direct LAB' evidence/wifi-position-flag.xml ||
    grep -Fq 'WifiDirectLabService' "evidence/package-$candidate_version.txt"
  }; then
    echo 'Retired Wi-Fi lab still present' >&2
    exit 1
  fi
  printf '%s\n' 'GPS_POSITION_FLAG=true' | tee evidence/wifi-position-flag.txt
fi
if [[ "${EXPECTED_PRIVATE_DIAGNOSTICS:-}" == true ]]; then
  if [[ "$candidate_version" -ge 53 ]]; then
    # +53 moved existing consent text inside a collapsed ExpansionTile.
    # Open that UI tile before asserting the same consent, data, and egress gates.
    privacy_point=''
    for attempt in {1..8}; do
      if dump_upgrade_ui; then
        privacy_point=$(python3 - evidence/wifi-position-flag.xml <<'PYTHON'
import re
import sys
import xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1])
except ET.ParseError:
    raise SystemExit(0)
label = 'Diagnostica privata gruppo Wi-Fi'
for node in root.iter('node'):
    text = node.get('text', '')
    desc = node.get('content-desc', '')
    if text == label or desc.splitlines()[:1] == [label]:
        bounds = re.fullmatch(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', node.get('bounds', ''))
        if bounds:
            left, top, right, bottom = map(int, bounds.groups())
            print((left + right) // 2, (top + bottom) // 2)
            break
PYTHON
)
        if [[ -n "$privacy_point" ]]; then
          read -r px py <<< "$privacy_point"
          timeout 15 adb shell input tap "$px" "$py"
          sleep 1
          break
        fi
      fi
      read -r width height < <(adb shell wm size | tail -1 | awk -F '[ x]+' '{print $(NF-1),$NF}')
      adb shell input swipe "$((width / 2))" "$((height * 3 / 4))" "$((width / 2))" "$((height / 3))" 350
    done
    if [[ -z "$privacy_point" ]]; then
      echo 'Missing +53 private diagnostic expansion tile; preserving failure' >&2
      exit 1
    fi
  fi
  diagnostics_label='Consenso attivo solo per la raccolta locale'
  diagnostics_result=cloud_available_local_consent_preserved_egress_denied
  if [[ "$cloud_off" == false && "$candidate_version" -ge 44 ]]; then
    diagnostics_label='Consenso attivo solo per la raccolta locale · P9 EU 330212'
    diagnostics_result=p9_eu_330212_local_consent_preserved_egress_denied
  fi
  if [[ "$cloud_off" == true ]]; then
    diagnostics_label='Tester attivo: synthetic-upgrade'
    diagnostics_result=cloud_off_local_consent_preserved_egress_denied
  fi
  for attempt in {1..12}; do
    if dump_upgrade_ui && grep -Fq "$diagnostics_label" evidence/wifi-position-flag.xml; then
      break
    fi
    # Test log is scrollable and the diagnostic card is below the header.
    read -r width height < <(adb shell wm size | tail -1 | awk -F '[ x]+' '{print $(NF-1),$NF}')
    adb shell input swipe "$((width / 2))" "$((height * 3 / 4))" "$((width / 2))" "$((height / 3))" 350
  done
  grep -Fq "$diagnostics_label" evidence/wifi-position-flag.xml
  if [[ "$cloud_off" == true ]]; then
    if grep -Fq 'Sincronizza ora' evidence/wifi-position-flag.xml; then
      echo 'Cloud sync is available in a cloud-off Release profile' >&2
      exit 1
    fi
  fi
  read_candidate_data "$diag/consent.json" > evidence/local-consent-after.json
  cmp evidence/local-consent-before.json evidence/local-consent-after.json
  if [[ "$release_baseline" == true ]]; then
    read_candidate_data "$diag/installation" | cmp - evidence/installation-before.txt
  fi
  for firewall in iptables ip6tables; do
    adb shell "$firewall" -w -C OUTPUT -m owner --uid-owner "$app_uid" -j REJECT
  done
  if [[ -n "${UPGRADE_EGRESS_PROBE:-}" ]]; then
    bash "$UPGRADE_EGRESS_PROBE" blocked-after "$PACKAGE" "$app_uid"
  fi
  printf 'PRIVATE_DIAGNOSTICS=%s\n' "$diagnostics_result" > evidence/private-diagnostics.txt
fi
if [[ "$shared_outing" == true ]]; then
  bash tools/android_smoke.sh --installed-shared-outing "$PACKAGE"
fi
if adb install -r "$base" > evidence/downgrade.txt 2>&1; then
  echo "::error::Downgrade incorrectly accepted"; exit 1
fi
grep -Fq INSTALL_FAILED_VERSION_DOWNGRADE evidence/downgrade.txt
echo "PASS: signed +$base_version to signed +$candidate_version in-place, synthetic preferences/diagnostics and permissions preserved, app launches, downgrade rejected." | tee evidence/result.txt
