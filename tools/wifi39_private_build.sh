#!/usr/bin/env bash
# Called only by the approved protected build step, from ConvoyMeshApp.
set -euo pipefail
set +x
umask 077
: "${SOURCE_COMMIT:?}" "${RUNNER_TEMP:?}"
test "$(git rev-parse HEAD)" = "$SOURCE_COMMIT"
if [[ ! "${CONVOY_LAB_POSTHOG_TOKEN:-}" =~ ^phc_[A-Za-z0-9_-]{16,200}$ ||
      "$CONVOY_LAB_POSTHOG_TOKEN" == phc_synthetic_* ]]; then
  echo 'Protected EU ingestion token missing or invalid' >&2
  exit 1
fi
defines=$(mktemp "$RUNNER_TEMP/convoy-wifi39-defines.XXXXXX")
trap 'rm -f -- "$defines"' EXIT
jq -n '{CONVOY_DIAG_AUTO_CLOUD:true, CONVOY_POSTHOG_TEMPORARILY_DISABLED:false,
        CONVOY_DIAG_BETA_TOKEN:env.CONVOY_LAB_POSTHOG_TOKEN}' > "$defines"
unset CONVOY_LAB_POSTHOG_TOKEN
flutter pub get --enforce-lockfile
flutter build apk --no-pub --debug \
  --dart-define=BUILD_COMMIT="$SOURCE_COMMIT" \
  --dart-define=CONVOY_APP_VERSION=0.7.7-outdoor+39 \
  --dart-define=CONVOY_DEFAULT_OUTDOOR=true \
  --dart-define=CONVOY_WIFI_DIRECT_LAB_INTEGRATED=true \
  --dart-define=CONVOY_WIFI_DIRECT_POSITIONS=true \
  --dart-define-from-file="$defines"
