# Sourced by the Lean Bash wrappers. Only a failed Android phase can request retry.
start_smoke_probe() {
  probe="${RUNNER_TEMP:?}/$1"
  mkdir -p "$probe"
  rm -f "$probe/adb-lost"
  touch "$probe/started"
  trap 'finish_smoke_probe "$?"' EXIT
}

finish_smoke_probe() {
  local rc=$1 result status=0
  if (( rc == 0 )); then return; fi
  echo "::error::Smoke failed in $phase (exit $rc)" >&2
  case "$rc" in 2|125|126|127) return ;; esac
  case "$phase" in package-identity|apk-integrity) return ;; esac
  result=$(timeout 10 adb shell getprop sys.boot_completed 2>&1) || status=$?
  printf 'ADB boot probe (exit %s): %s\n' "$status" "$result" >&2
  if (( status == 124 )) || [[ "$result" == 0 || "$result" == *"device offline"* ||
      "$result" == *"no devices/emulators found"* || "$result" == *"device 'emulator-"*"' not found"* ]]; then
    touch "$probe/adb-lost"
  fi
}
