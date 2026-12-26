#!/usr/bin/env bash
set -euo pipefail
port=38039
if [[ $# == 0 || "${1:-}" == listeners ]]; then
  if [[ "${1:-}" == listeners ]]; then
    bash "$(dirname "$0")/android_require_root.sh"
    test "$(timeout 10 adb shell getprop ro.build.version.sdk | tr -d '\r')" = 35
    qemu=$(timeout 10 adb shell getprop ro.kernel.qemu | tr -d '\r')
    if [[ "$qemu" != 1 ]]; then
      qemu=$(timeout 10 adb shell getprop ro.boot.qemu | tr -d '\r')
    fi
    test "$qemu" = 1
  else
    test "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" = 35
    adb root
    timeout 30 adb wait-for-device
  fi
  # Guest-side fail-closed isolation before either APK is installed or run.
  # Only loopback and the emulator's out-of-band ADB channel are needed.
  for firewall in iptables ip6tables; do
    adb shell "$firewall" -w -I OUTPUT 1 '!' -o lo -j REJECT
    adb shell "$firewall" -w -C OUTPUT '!' -o lo -j REJECT
  done
  for address in 127.0.0.1 ::1; do
    adb shell "nohup /system/bin/toybox nc -L -s $address -p $port /system/bin/echo convoy-probe >/dev/null 2>&1 </dev/null &"
  done
  if [[ "${1:-}" == listeners ]]; then
    mkdir -p probe-evidence
    exit
  fi
  export UPGRADE_EGRESS_PROBE="$PWD/tools/wifi39_api35_probe.sh"
  export EXPECTED_PRIVATE_DIAGNOSTICS=true EXPECTED_WIFI_POSITION_FLAG=true
  bash tools/android_wifi23_signed_upgrade.sh "$RUNNER_TEMP/convoy-api35-probe/38.apk" "$RUNNER_TEMP/convoy-api35-probe/39.apk" 38 39
  cp evidence/{result,private-diagnostics,wifi-position-flag,downgrade}.txt probe-evidence/
  exit
fi

phase=$1 package=$2 uid=$3
if [[ "${UPGRADE_RELEASE_BASELINE:-}" == true ]]; then
  identity=(su "$uid")
else
  identity=(run-as "$package")
fi
test "$(adb shell "${identity[@]}" id -u | tr -d '\r')" = "$uid"
for address in 127.0.0.1 ::1; do
  # Verify the same listener is live even when the app UID is blocked.
  server=$(timeout 8 adb shell /system/bin/toybox nc -w 2 -W 2 "$address" "$port")
  [[ "$server" == *convoy-probe* ]]
  status=0
  response=$(timeout 8 adb shell "${identity[@]}" /system/bin/toybox nc -w 2 -W 2 "$address" "$port" 2>&1) || status=$?
  case "$phase" in
    reachable) [[ "$status" == 0 && "$response" == *convoy-probe* ]] ;;
    blocked-*)
      [[ "$status" == 1 && "$response" =~ (refused|permitted|denied) ]]
      ;;
    *) exit 2 ;;
  esac
  printf 'API35 phase=%s endpoint=%s app_uid=%s connection_status=%s\n' "$phase" "$address" "$uid" "$status" | tee -a probe-evidence/egress.txt
done
