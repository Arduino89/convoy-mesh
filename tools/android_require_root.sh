#!/usr/bin/env bash
# The emulator can restart adbd immediately after reporting boot completion.
set -euo pipefail

for attempt in 1 2 3; do
  timeout 10 adb wait-for-device || continue
  if [[ "$(timeout 10 adb shell id -u | tr -d '\r')" == 0 ]]; then
    exit 0
  fi
  timeout 10 adb root || true
  sleep 2
done
timeout 10 adb wait-for-device
test "$(timeout 10 adb shell id -u | tr -d '\r')" = 0
