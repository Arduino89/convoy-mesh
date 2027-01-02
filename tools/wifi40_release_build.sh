#!/usr/bin/env bash
# Run from the reviewed ConvoyMeshApp checkout. A single universal APK.
set -euo pipefail
set +x
umask 077
source_commit=${SOURCE_COMMIT:?}
test "$(git rev-parse HEAD)" = "$source_commit"
version=$(sed -n 's/^version: //p' pubspec.yaml)
case "${1:?public-test or protected}" in
  public-test)
    code=${PUBLIC_TEST_VERSION_CODE:-40}
    [[ "$code" =~ ^[0-9]+$ ]]
    test "$version" = "0.7.7-outdoor+$code"
    flags=(--dart-define=CONVOY_POSTHOG_TEMPORARILY_DISABLED=true)
    ;;
  private-42)
    test "$version" = "0.7.7-outdoor+42"
    flags=(--dart-define=CONVOY_SHARED_OUTING=true
      --dart-define=CONVOY_DIAG_AUTO_CLOUD=false
      --dart-define=CONVOY_POSTHOG_TEMPORARILY_DISABLED=true)
    ;;
  private-p9-cloud-off|private-ble-cloud-off)
    code=${EXPECTED_VERSION_CODE:?}
    [[ "$code" =~ ^[1-9][0-9]*$ && "$code" -ge 42 ]]
    test "$version" = "0.7.7-outdoor+$code"
    shared=false
    if [[ "$1" == private-p9-cloud-off ]]; then shared=true; fi
    flags=(--dart-define=CONVOY_SHARED_OUTING="$shared"
      --dart-define=CONVOY_DIAG_AUTO_CLOUD=false
      --dart-define=CONVOY_POSTHOG_TEMPORARILY_DISABLED=true)
    ;;
  protected|protected-41|private-p9-eu-330212)
    code=40
    if [[ "$1" == protected-41 ]]; then code=41; fi
    if [[ "$1" == private-p9-eu-330212 ]]; then
      code=${EXPECTED_VERSION_CODE:?}
      [[ "$code" =~ ^[1-9][0-9]*$ && "$code" -ge 44 ]]
    fi
    test "$version" = "0.7.7-outdoor+$code"
    [[ "${CONVOY_LAB_POSTHOG_TOKEN:-}" =~ ^phc_[A-Za-z0-9_-]{16,200}$ &&
      "$CONVOY_LAB_POSTHOG_TOKEN" != phc_synthetic_* ]]
    if [[ "$1" == private-p9-eu-330212 ]]; then
      # Independent owner reference, never computed from the candidate as its own authority.
      if [[ ! "${CONVOY_EU_330212_TOKEN_SHA256:-}" =~ ^[0-9a-f]{64}$ ]] ||
         [[ "$(printf %s "$CONVOY_LAB_POSTHOG_TOKEN" | sha256sum)" != "$CONVOY_EU_330212_TOKEN_SHA256  -" ]]; then
        echo "Invalid or mismatched EU 330212 ingestion reference" >&2
        exit 1
      fi
      unset CONVOY_EU_330212_TOKEN_SHA256
    fi
    defines=$(mktemp "${RUNNER_TEMP:?}/convoy-wifi40-defines.XXXXXX")
    trap 'rm -f -- "$defines"' EXIT
    jq -n '{CONVOY_DIAG_AUTO_CLOUD:true, CONVOY_POSTHOG_TEMPORARILY_DISABLED:false,
      CONVOY_DIAG_BETA_TOKEN:env.CONVOY_LAB_POSTHOG_TOKEN}' > "$defines"
    flags=(--dart-define-from-file="$defines")
    if [[ "$1" == private-p9-eu-330212 ]]; then
      flags+=(--dart-define=CONVOY_SHARED_OUTING=true --dart-define=CONVOY_P9_EU_330212=true)
    fi
    ;;
  *) exit 2 ;;
esac
unset CONVOY_LAB_POSTHOG_TOKEN
# Preserve old profiles only for pinned sources which declare this flag.
test -r lib/main.dart
if grep -Fq 'CONVOY_WIFI_DIRECT_LAB_INTEGRATED' lib/main.dart; then
  flags+=(--dart-define=CONVOY_WIFI_DIRECT_LAB_INTEGRATED=true)
fi
export ORG_GRADLE_PROJECT_convoyOutdoorLab=true
flutter build apk --no-pub --release \
  --dart-define=BUILD_COMMIT="$source_commit" \
  --dart-define=CONVOY_APP_VERSION="$version" \
  --dart-define=CONVOY_DEFAULT_OUTDOOR=true \
  --dart-define=CONVOY_WIFI_DIRECT_POSITIONS=true "${flags[@]}"
