#!/usr/bin/env bash
# Unified deterministic CLI and runner helper for Convoy Mesh Lean Delivery (+43+).
# Reuses existing Release builder, payload verifier, ConvoyApkCertificate, CMS AES-256-GCM
# envelope (paired with CONVOY_WIFI23_RECIPIENT_PEM in convoy-beta-signing), and Sites atomic stage.
# Never prints secrets, private keys, keystore passwords, or raw bearer tokens.
set -euo pipefail
set +x
umask 077

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd)

if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
  EXPECTED_REPO=Arduino89/convoy-mesh
  EXPECTED_BRANCH=experiment/wifi-direct-offline-lab-20261121
  PINNED_OWNER_CERT=dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965
  PINNED_TRANSPORT_CERT=7f4441ae6dea4a2821c8b03d41ddcdad8bf19d7b543352155048fab39bb95921
  TRANSPORT_CERT_PEM="$REPO_ROOT/docs/delivery/convoy-transport-recipient.pem"
  SITE_ID=appgprj_6b0475c8e9348191bd3b3a0715880f9c
  SITE_REMOTE="https://git.chatgpt-team.site/58a70ba3-41f5-47ae-afae-59a6e052ab91/$SITE_ID.git"
else
  EXPECTED_REPO=${CONVOY_EXPECTED_REPO:-Arduino89/convoy-mesh}
  EXPECTED_BRANCH=${CONVOY_EXPECTED_BRANCH:-experiment/wifi-direct-offline-lab-20261121}
  PINNED_OWNER_CERT=${CONVOY_FIXTURE_OWNER_CERT:-dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965}
  PINNED_TRANSPORT_CERT=${CONVOY_FIXTURE_TRANSPORT_CERT:-7f4441ae6dea4a2821c8b03d41ddcdad8bf19d7b543352155048fab39bb95921}
  TRANSPORT_CERT_PEM=${CONVOY_TRANSPORT_CERT_PEM:-$REPO_ROOT/docs/delivery/convoy-transport-recipient.pem}
  SITE_ID=${CONVOY_SITE_ID:-appgprj_6b0475c8e9348191bd3b3a0715880f9c}
  SITE_REMOTE=${CONVOY_SITE_REMOTE:-https://git.chatgpt-team.site/58a70ba3-41f5-47ae-afae-59a6e052ab91/$SITE_ID.git}
fi

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

find_build_tools() {
  if [[ -n "${ANDROID_BUILD_TOOLS:-}" && -d "$ANDROID_BUILD_TOOLS" ]]; then
    printf '%s\n' "$ANDROID_BUILD_TOOLS"
    return 0
  fi
  local sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/opt/android-sdk}}
  [[ -d "$sdk/build-tools" ]] || die "Android SDK build-tools not found under $sdk"
  local bt
  bt=$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1)
  [[ -n "$bt" && -x "$bt/apksigner" && -x "$bt/aapt" && -x "$bt/zipalign" ]] ||
    die "Incomplete Android build-tools in $sdk/build-tools"
  printf '%s\n' "$bt"
}

verify_transport_cert_file() {
  local pem=$1 expected_sha=${2:-$PINNED_TRANSPORT_CERT} min_seconds=${3:-86400}
  [[ -f "$pem" ]] || die "Transport recipient PEM missing: $pem"
  if grep -Eq 'PRIVATE KEY' "$pem"; then
    die "Refusing transport certificate file containing private key material: $pem"
  fi
  local actual_sha
  actual_sha=$(openssl x509 -in "$pem" -outform DER 2>/dev/null | sha256sum | awk '{print $1}') ||
    die "Invalid X.509 certificate: $pem"
  [[ "$actual_sha" == "$expected_sha" ]] ||
    die "Transport recipient DER SHA-256 mismatch: expected $expected_sha, got $actual_sha"
  if ! openssl x509 -in "$pem" -checkend "$min_seconds" -noout >/dev/null 2>&1; then
    local end_date
    end_date=$(openssl x509 -in "$pem" -enddate -noout 2>/dev/null | cut -d= -f2- || echo "unknown")
    die "Transport recipient certificate expires within ${min_seconds}s (notAfter=$end_date). Rotate CONVOY_WIFI23_RECIPIENT_PEM and docs/delivery/convoy-transport-recipient.pem before proceeding."
  fi
  if ! openssl x509 -in "$pem" -checkend $((14 * 86400)) -noout >/dev/null 2>&1; then
    local warn_date
    warn_date=$(openssl x509 -in "$pem" -enddate -noout 2>/dev/null | cut -d= -f2- || echo "soon")
    printf 'WARNING: Transport recipient X.509 expires within 14 days (%s); schedule rotation.\n' "$warn_date" >&2
  fi
}

verify_apk_identity_and_cert() (
  apk=$1 expected_pkg=$2 expected_code=$3 expected_ver_name=$4 expected_cert=${5:-}
  bt=$(find_build_tools)
  tmp=$(mktemp -d "${RUNNER_TEMP:-/tmp}/convoy-apkcheck.XXXXXX")
  trap 'rm -rf -- "$tmp"' EXIT
  "$bt/aapt" dump badging "$apk" > "$tmp/badging.txt"
  grep -Fq "package: name='$expected_pkg' versionCode='$expected_code' versionName='$expected_ver_name'" "$tmp/badging.txt" ||
    die "APK package/version mismatch for $apk (expected $expected_pkg $expected_ver_name+$expected_code)"
  grep -Fxq "application-label:'Convoy Outdoor LAB'" "$tmp/badging.txt" ||
    die "APK application-label mismatch for $apk"
  if grep -Fxq "application-debuggable" "$tmp/badging.txt"; then
    die "Refusing debuggable APK in Release pipeline: $apk"
  fi
  grep -Fxq "native-code: 'arm64-v8a' 'armeabi-v7a' 'x86_64'" "$tmp/badging.txt" ||
    die "APK missing universal ABIs (arm64-v8a, armeabi-v7a, x86_64): $apk"
  min_sdk=$(sed -n "s/^sdkVersion:'\([0-9][0-9]*\)'$/\1/p" "$tmp/badging.txt")
  [[ "$min_sdk" =~ ^[0-9]+$ && "$min_sdk" -le 29 ]] ||
    die "APK minSdkVersion ($min_sdk) exceeds field compatibility bound 29"
  "$bt/zipalign" -c -P 16 4 "$apk" || die "APK failed 16 KiB page zipalign verification: $apk"
  "$bt/apksigner" verify "$apk" >/dev/null || die "APK signature invalid: $apk"
  jar="$bt/lib/apksigner.jar"
  javac -cp "$jar" -d "$tmp" "$REPO_ROOT/tools/ConvoyApkCertificate.java"
  if [[ -n "$expected_cert" ]]; then
    java -cp "$jar:$tmp" ConvoyApkCertificate "$apk" "$expected_cert" >/dev/null ||
      die "APK certificate does not match pinned owner SHA-256 ($expected_cert): $apk"
  else
    if java -cp "$jar:$tmp" ConvoyApkCertificate "$apk" "$PINNED_OWNER_CERT" >/dev/null 2>&1; then
      die "Unsigned/CI candidate APK unexpectedly carries the permanent owner certificate"
    fi
  fi
)

cloud_mode_for() {
  [[ "$2" =~ ^[1-9][0-9]*$ ]] || die "Invalid version code"
  case "$1" in
    private-p9-eu-330212) [[ "$2" -ge 44 ]] || die "EU requires +44 or later"; echo p9-eu-330212 ;;
    private-p9-cloud-off|private-ble-cloud-off) echo cloud-off ;;
    *) die "Missing or unknown private profile" ;;
  esac
}

approval_line_for() {
  local version=$1 profile=$2 source=$3 payload=$4
  local mode label=OFF
  mode=$(cloud_mode_for "$profile" "$version")
  if [[ "$mode" == p9-eu-330212 ]]; then label="P9 EU 330212"; fi
  printf 'CONVOY-BETA APPROVO +%s %s CLOUD %s %s PAYLOAD %s\n' "$version" "$profile" "$label" "$source" "$payload"
}

cmd_dev_check() {
  local dart_test="" run_kotlin=false run_analyze=false run_debug_apk=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --test) dart_test=${2:?}; shift 2 ;;
      --kotlin) run_kotlin=true; shift ;;
      --analyze) run_analyze=true; shift ;;
      --debug-apk) run_debug_apk=true; shift ;;
      *) die "Unknown dev-check flag: $1" ;;
    esac
  done
  cat <<'BANNER'
[Convoy Lean Dev-Check — NON-DISTRIBUTABLE PROFILE]
Runtime differences vs Release checkpoint:
  - Debug/JIT mode: assertions ON, debuggable=true, VM service enabled, CI debug key.
  - Does NOT prove R8/AOT tree-shaking, 3-ABI universal packaging, permanent owner signature, or API 35 Release upgrade.
  - Use convoy-beta-candidate.yml (Release checkpoint) before any beta signing request.
BANNER
  (
    cd "$REPO_ROOT/ConvoyMeshApp"
    if [[ -n "$dart_test" ]]; then
      flutter test --no-pub --reporter compact "$dart_test"
    fi
    if [[ "$run_analyze" == true ]]; then
      flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings
    fi
    if [[ "$run_kotlin" == true ]]; then
      (cd android && bash gradlew :app:testDebugUnitTest)
    fi
    if [[ "$run_debug_apk" == true ]]; then
      ORG_GRADLE_PROJECT_convoyOutdoorLab=true flutter build apk --no-pub --debug \
        --dart-define=BUILD_COMMIT=local-dev-check \
        --dart-define=CONVOY_DEFAULT_OUTDOOR=true \
        --dart-define=CONVOY_WIFI_DIRECT_LAB_INTEGRATED=true \
        --dart-define=CONVOY_WIFI_DIRECT_POSITIONS=true \
        --dart-define=CONVOY_POSTHOG_TEMPORARILY_DISABLED=true
    fi
  )
}

cmd_prepare_candidate() {
  local version="" source="" profile=""
  local out="$REPO_ROOT/.github/convoy-beta-candidate-request.json"
  local gradle_key="setup-java-Linux-x64-gradle-02bcd05eaad84ee987d7a87bccc3875dcb1dac3a807ee435b04be3a3fd788b52"
  local gradle_id="11723945211"
  local gradle_ver="737c28244852a198222b369105e76acb7dc832e9466ecd37795cbc118173ec98"
  local wrapper_key="setup-java-Linux-x64-gradle-wrapper-fbf071ce82cad004b581d08622861b1e904a10cbf4c44b65a3f525e54d0e5390"
  local wrapper_id="10891421612"
  local wrapper_ver="d53a6e82396c03cae2c3f19cb61dbb678b47909354588ff96d1738df1a753ff4"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --version) version=${2:?}; shift 2 ;;
      --source) source=${2,,}; shift 2 ;;
      --profile) profile=${2:?}; shift 2 ;;
      --out) out=${2:?}; shift 2 ;;
      --unpin-gradle-cache) gradle_id="null"; wrapper_id="null"; shift ;;
      *) die "Unknown prepare-candidate option: $1" ;;
    esac
  done
  [[ "$version" =~ ^[1-9][0-9]*$ && "$version" -ge 43 ]] || die "--version must be integer >= 43"
  [[ "$source" =~ ^[0-9a-f]{40}$ ]] || die "--source must be 40-hex commit SHA"
  cloud_mode_for "$profile" "$version" >/dev/null
  verify_transport_cert_file "$TRANSPORT_CERT_PEM" "$PINNED_TRANSPORT_CERT" 86400
  local pubspec_ver
  pubspec_ver=$(git -C "$REPO_ROOT" show "$source:ConvoyMeshApp/pubspec.yaml" 2>/dev/null | sed -n 's/^version: //p') ||
    die "Cannot read ConvoyMeshApp/pubspec.yaml at commit $source"
  [[ "$pubspec_ver" == "0.7.7-outdoor+$version" ]] ||
    die "pubspec.yaml at $source has version '$pubspec_ver', expected '0.7.7-outdoor+$version'"

  jq -n \
    --argjson version "$version" \
    --arg source "$source" \
    --arg profile "$profile" \
    --arg recipient "$PINNED_TRANSPORT_CERT" \
    --arg gk "$gradle_key" --argjson gid "$gradle_id" --arg gv "$gradle_ver" \
    --arg wk "$wrapper_key" --argjson wid "$wrapper_id" --arg wv "$wrapper_ver" \
    '{
      schema: "convoy-lean-candidate-v1",
      version_code: $version,
      version_name: "0.7.7-outdoor",
      package: "com.example.convoy_mesh.outdoor",
      source_sha: $source,
      profile: $profile,
      cloud_mode: (if $profile == "private-p9-eu-330212" then "p9-eu-330212" else "cloud-off" end),
      transport_recipient_sha256: $recipient,
      gradle_cache_key: $gk,
      gradle_cache_id: $gid,
      gradle_cache_version: $gv,
      gradle_wrapper_cache_key: $wk,
      gradle_wrapper_cache_id: $wid,
      gradle_wrapper_cache_version: $wv
    }' > "$out"
  printf 'Wrote candidate request to %s\n' "$out"
}

cmd_preflight_candidate() {
  local req=${1:-$REPO_ROOT/.github/convoy-beta-candidate-request.json}
  [[ -f "$req" ]] || die "Candidate request missing: $req"
  test "${GITHUB_REPOSITORY:-$EXPECTED_REPO}" = "$EXPECTED_REPO" || die "Unexpected repository"
  test "${GITHUB_REF_NAME:-$EXPECTED_BRANCH}" = "$EXPECTED_BRANCH" || die "Unexpected branch"

  local version source profile recipient
  version=$(jq -er '
    select(
      .schema == "convoy-lean-candidate-v1" and
      .version_name == "0.7.7-outdoor" and
      .package == "com.example.convoy_mesh.outdoor" and
      (.cloud_mode | type == "string") and
      (.version_code | type == "number" and (. >= 43) and (. == floor)) and
      (.profile == "private-p9-cloud-off" or .profile == "private-ble-cloud-off" or .profile == "private-p9-eu-330212") and
      (.source_sha | type == "string" and test("^[0-9a-f]{40}$")) and
      (.transport_recipient_sha256 | type == "string" and test("^[0-9a-f]{64}$"))
    ) | .version_code' "$req") || die "Invalid candidate request schema in $req"
  source=$(jq -er '.source_sha' "$req")
  profile=$(jq -er '.profile' "$req")
  local mode
  mode=$(cloud_mode_for "$profile" "$version")
  [[ "$(jq -er '.cloud_mode' "$req")" == "$mode" ]] || die "Profile/cloud mode mismatch"
  recipient=$(jq -er '.transport_recipient_sha256' "$req")
  [[ "$recipient" == "$PINNED_TRANSPORT_CERT" ]] || die "Unexpected transport recipient fingerprint in candidate request"
  verify_transport_cert_file "$TRANSPORT_CERT_PEM" "$recipient" 86400

  if [[ -n "${CANDIDATE_SOURCE_DIR:-}" && -f "$CANDIDATE_SOURCE_DIR/ConvoyMeshApp/pubspec.yaml" ]]; then
    local actual_head pub_ver
    actual_head=$(git -C "$CANDIDATE_SOURCE_DIR" rev-parse HEAD)
    [[ "$actual_head" == "$source" ]] || die "Candidate checkout HEAD ($actual_head) != requested source_sha ($source)"
    pub_ver=$(sed -n 's/^version: //p' "$CANDIDATE_SOURCE_DIR/ConvoyMeshApp/pubspec.yaml")
    [[ "$pub_ver" == "0.7.7-outdoor+$version" ]] ||
      die "Candidate pubspec.yaml version ($pub_ver) != 0.7.7-outdoor+$version"
  fi

  local gid wid gk gv wk wv
  gid=$(jq -r '.gradle_cache_id // "null"' "$req")
  wid=$(jq -r '.gradle_wrapper_cache_id // "null"' "$req")
  gk=$(jq -r '.gradle_cache_key // ""' "$req")
  gv=$(jq -r '.gradle_cache_version // ""' "$req")
  wk=$(jq -r '.gradle_wrapper_cache_key // ""' "$req")
  wv=$(jq -r '.gradle_wrapper_cache_version // ""' "$req")
  local use_pinned_cache=false
  if [[ "$gid" != "null" && "$wid" != "null" ]]; then
    use_pinned_cache=true
    if [[ "${CONVOY_VERIFY_REMOTE_CACHES:-false}" == true ]]; then
      local ref_full="refs/heads/${GITHUB_REF_NAME:-$EXPECTED_BRANCH}"
      for spec in "$gk:$gid:$gv" "$wk:$wid:$wv"; do
        IFS=: read -r ckey cid cver <<< "$spec"
        gh api --method GET "repos/$EXPECTED_REPO/actions/caches" -f "key=$ckey" --paginate |
          jq -se --arg key "$ckey" --arg ref "$ref_full" --argjson id "$cid" --arg version "$cver" '
            [.[].actions_caches[] | select(.key == $key and .version == $version)] |
            length == 1 and (.[0] | .id == $id and .ref == $ref and .size_in_bytes > 0)
          ' >/dev/null || die "Reviewed Gradle cache unavailable or ambiguous: $ckey"
      done
    fi
  fi

  local shared_outing=false
  if [[ "$profile" != "private-ble-cloud-off" ]]; then shared_outing=true; fi
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
      printf 'version_code=%s\n' "$version"
      printf 'source_sha=%s\n' "$source"
      printf 'profile=%s\n' "$profile"
      printf 'shared_outing=%s\n' "$shared_outing"
      printf 'use_pinned_cache=%s\n' "$use_pinned_cache"
      printf 'gradle_cache_key=%s\n' "$gk"
      printf 'gradle_wrapper_cache_key=%s\n' "$wk"
    } >> "$GITHUB_OUTPUT"
  fi
}

cmd_seal_candidate() {
  local req=$1 apk=$2 out_dir=$3
  [[ -f "$req" && -f "$apk" ]] || die "seal-candidate requires <request.json> <app-release.apk> <out_dir>"
  local version source profile recipient
  version=$(jq -er '.version_code' "$req")
  source=$(jq -er '.source_sha' "$req")
  profile=$(jq -er '.profile' "$req")
  local mode
  mode=$(cloud_mode_for "$profile" "$version")
  [[ "$(jq -er '.cloud_mode' "$req")" == "$mode" ]] || die "Profile/cloud mode mismatch"
  recipient=$(jq -er '.transport_recipient_sha256' "$req")
  verify_transport_cert_file "$TRANSPORT_CERT_PEM" "$recipient" 86400
  verify_apk_identity_and_cert "$apk" "com.example.convoy_mesh.outdoor" "$version" "0.7.7-outdoor" ""

  local apk_sha payload_sha apk_bytes cipher_sha
  apk_sha=$(sha256sum "$apk" | awk '{print $1}')
  apk_bytes=$(stat -c%s "$apk")
  payload_sha=$(python3 "$REPO_ROOT/tools/apk_payload_sha256.py" "$apk")
  mkdir -p "$out_dir"
  openssl cms -encrypt -binary -aes-256-gcm -outform DER \
    -in "$apk" -out "$out_dir/candidate-release.apk.cms" "$TRANSPORT_CERT_PEM"
  cipher_sha=$(sha256sum "$out_dir/candidate-release.apk.cms" | awk '{print $1}')

  local shared_outing=false
  if [[ "$profile" != "private-ble-cloud-off" ]]; then shared_outing=true; fi
  jq -n \
    --arg source "$source" \
    --arg run "${GITHUB_RUN_ID:-local}" \
    --argjson attempt "${GITHUB_RUN_ATTEMPT:-1}" \
    --arg profile "$profile" \
    --argjson version "$version" \
    --arg apk_sha "$apk_sha" \
    --argjson apk_bytes "$apk_bytes" \
    --arg payload_sha "$payload_sha" \
    --arg cipher_sha "$cipher_sha" \
    --arg recipient "$recipient" \
    --argjson shared "$shared_outing" \
    '{
      schema: "convoy-lean-candidate-receipt-v1",
      stage: "candidate_tested",
      distributable: false,
      upgrade_verified: false,
      owner_signed: false,
      source_sha: $source,
      candidate_run: $run,
      candidate_attempt: $attempt,
      package: "com.example.convoy_mesh.outdoor",
      version_name: "0.7.7-outdoor",
      version_code: $version,
      profile: $profile,
      cloud_mode: (if $profile == "private-p9-eu-330212" then "p9-eu-330212" else "cloud-off" end),
      build_type: "release",
      abis: ["arm64-v8a", "armeabi-v7a", "x86_64"],
      shared_outing_enabled: $shared,
      apk_sha256: $apk_sha,
      apk_bytes: $apk_bytes,
      payload_sha256: $payload_sha,
      ciphertext_sha256: $cipher_sha,
      recipient_certificate_sha256: $recipient,
      smoke_api: 35
    }' > "$out_dir/candidate-receipt.json"
}

cmd_print_approval() {
  local receipt=$1
  [[ -f "$receipt" ]] || die "Candidate receipt not found: $receipt"
  local version profile source payload
  version=$(jq -er 'select(.stage == "candidate_tested") | .version_code' "$receipt")
  profile=$(jq -er '.profile' "$receipt")
  source=$(jq -er '.source_sha' "$receipt")
  payload=$(jq -er '.payload_sha256' "$receipt")
  approval_line_for "$version" "$profile" "$source" "$payload"
}

cmd_seal_baseline() {
  local apk="" version="" out_dir=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --apk) apk=${2:?}; shift 2 ;;
      --version) version=${2:?}; shift 2 ;;
      --out-dir) out_dir=${2:?}; shift 2 ;;
      *) die "Unknown seal-baseline option: $1" ;;
    esac
  done
  [[ -f "$apk" && "$version" =~ ^[1-9][0-9]*$ && "$version" -ge 41 && -n "$out_dir" ]] ||
    die "Usage: seal-baseline --apk <Convoy-Outdoor-Beta-N.apk> --version <N> --out-dir <dir>"
  verify_transport_cert_file "$TRANSPORT_CERT_PEM" "$PINNED_TRANSPORT_CERT" 86400
  verify_apk_identity_and_cert "$apk" "com.example.convoy_mesh.outdoor" "$version" "0.7.7-outdoor" "$PINNED_OWNER_CERT"

  local apk_sha apk_bytes payload_sha tmp_cms cipher_sha
  apk_sha=$(sha256sum "$apk" | awk '{print $1}')
  apk_bytes=$(stat -c%s "$apk")
  payload_sha=$(python3 "$REPO_ROOT/tools/apk_payload_sha256.py" "$apk")
  mkdir -p "$out_dir"
  rm -f -- "$out_dir"/part-* "$out_dir/baseline-manifest.json"
  local _cleanup
  tmp_cms=$(mktemp "${RUNNER_TEMP:-/tmp}/convoy-base-cms.XXXXXX")
  printf -v _cleanup 'rm -f -- %q' "$tmp_cms"
  trap "$_cleanup" EXIT
  openssl cms -encrypt -binary -aes-256-gcm -outform DER \
    -in "$apk" -out "$tmp_cms" "$TRANSPORT_CERT_PEM"
  cipher_sha=$(sha256sum "$tmp_cms" | awk '{print $1}')
  split -b 20000000 -d -a 2 "$tmp_cms" "$out_dir/part-"
  test "$(cat "$out_dir"/part-* | sha256sum | awk '{print $1}')" = "$cipher_sha" ||
    die "Baseline ciphertext split verification failed"

  python3 - "$out_dir" "$version" "$apk_sha" "$apk_bytes" "$payload_sha" "$cipher_sha" "$PINNED_OWNER_CERT" "$PINNED_TRANSPORT_CERT" <<'PY'
import hashlib, json, sys
from pathlib import Path
out_dir, ver, apk_sha, apk_bytes, payload_sha, cipher_sha, owner_cert, recip_cert = sys.argv[1:]
p = Path(out_dir)
parts = []
for part in sorted(p.glob("part-*")):
    parts.append({
        "name": part.name,
        "bytes": part.stat().st_size,
        "sha256": hashlib.sha256(part.read_bytes()).hexdigest(),
    })
manifest = {
    "schema": "convoy-lean-encrypted-baseline-v1",
    "package": "com.example.convoy_mesh.outdoor",
    "version_name": "0.7.7-outdoor",
    "version_code": int(ver),
    "certificate_sha256": owner_cert,
    "apk_sha256": apk_sha,
    "apk_bytes": int(apk_bytes),
    "payload_sha256": payload_sha,
    "ciphertext_sha256": cipher_sha,
    "recipient_certificate_sha256": recip_cert,
    "parts": parts,
}
(p / "baseline-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
PY
  printf 'Sealed encrypted baseline +%s (%s bytes, ciphertext_sha256=%s) into %s\n' \
    "$version" "$apk_bytes" "$cipher_sha" "$out_dir"
}

cmd_prepare_delivery() {
  local op="sign-and-upgrade" deliver_sites=false comment="" out="$REPO_ROOT/.github/convoy-beta-delivery-request.json"
  local cand_receipt="" cand_run="" cand_attempt=""
  local base_ver="" base_source="artifact" base_sha="" base_bytes=""
  local base_run="null" base_attempt="null" base_commit="null" base_cipher="null"
  local pre_run="null" pre_attempt="null" val_run="null" val_attempt="null" signed_sha="null"
  local version="" profile="" source="" payload="" cand_apk_sha="null" cand_cipher_sha="null"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --operation) op=${2:?}; shift 2 ;;
      --deliver-sites) die "Use a separate --operation deliver-sites" ;;
      --comment) comment=${2:?}; shift 2 ;;
      --candidate-receipt) cand_receipt=${2:?}; shift 2 ;;
      --candidate-run) cand_run=${2:?}; shift 2 ;;
      --candidate-attempt) cand_attempt=${2:?}; shift 2 ;;
      --version) version=${2:?}; shift 2 ;;
      --profile) profile=${2:?}; shift 2 ;;
      --source) source=${2,,}; shift 2 ;;
      --payload-sha256) payload=${2,,}; shift 2 ;;
      --signed-apk-sha256) signed_sha="\"${2,,}\""; shift 2 ;;
      --signed-preupgrade-run) pre_run="\"${2:?}\""; shift 2 ;;
      --signed-preupgrade-attempt) pre_attempt=${2:?}; shift 2 ;;
      --validated-run) val_run="\"${2:?}\""; shift 2 ;;
      --validated-attempt) val_attempt=${2:?}; shift 2 ;;
      --base-version) base_ver=${2:?}; shift 2 ;;
      --base-source) base_source=${2:?}; shift 2 ;;
      --base-sha256) base_sha=${2,,}; shift 2 ;;
      --base-bytes) base_bytes=${2:?}; shift 2 ;;
      --base-validated-run) base_run="\"${2:?}\""; shift 2 ;;
      --base-validated-attempt) base_attempt=${2:?}; shift 2 ;;
      --base-encrypted-commit) base_commit="\"${2,,}\""; shift 2 ;;
      --base-ciphertext-sha256) base_cipher="\"${2,,}\""; shift 2 ;;
      --out) out=${2:?}; shift 2 ;;
      *) die "Unknown prepare-delivery option: $1" ;;
    esac
  done
  if [[ -n "$cand_receipt" ]]; then
    [[ -f "$cand_receipt" ]] || die "Candidate receipt missing: $cand_receipt"
    version=$(jq -er '.version_code' "$cand_receipt")
    profile=$(jq -er '.profile' "$cand_receipt")
    source=$(jq -er '.source_sha' "$cand_receipt")
    payload=$(jq -er '.payload_sha256' "$cand_receipt")
    cand_apk_sha="\"$(jq -er '.apk_sha256' "$cand_receipt")\""
    cand_cipher_sha="\"$(jq -er '.ciphertext_sha256' "$cand_receipt")\""
    if [[ "$version" =~ ^[1-9][0-9]*$ && "$version" -ge 53 ]]; then
      local receipt_run receipt_attempt
      receipt_run=$(jq -er '.candidate_run | strings | select(test("^[1-9][0-9]*$"))' "$cand_receipt")
      receipt_attempt=$(jq -er '.candidate_attempt | numbers | select(. >= 1 and . == floor)' "$cand_receipt")
      [[ -z "$cand_run" || "$cand_run" == "$receipt_run" ]] || die "Candidate run disagrees with receipt"
      [[ -z "$cand_attempt" || "$cand_attempt" == "$receipt_attempt" ]] || die "Candidate attempt disagrees with receipt"
      cand_run=$receipt_run
      cand_attempt=$receipt_attempt
    else
      [[ -n "$cand_run" ]] || cand_run=$(jq -er '.candidate_run' "$cand_receipt")
    fi
  fi
  cand_attempt=${cand_attempt:-1}
  local cand_run_json="null"
  if [[ -n "$cand_run" ]]; then cand_run_json="\"$cand_run\""; fi
  [[ "$comment" =~ ^[1-9][0-9]*$ ]] || die "--comment must be PR #10 numeric comment ID"
  [[ "$version" =~ ^[1-9][0-9]*$ && "$base_ver" =~ ^[1-9][0-9]*$ && "$version" -gt "$base_ver" ]] ||
    die "Valid --version > --base-version required"
  [[ "$base_sha" =~ ^[0-9a-f]{64}$ && "$base_bytes" =~ ^[1-9][0-9]*$ ]] ||
    die "--base-sha256 (64-hex) and --base-bytes required"
  cloud_mode_for "$profile" "$version" >/dev/null
  verify_transport_cert_file "$TRANSPORT_CERT_PEM" "$PINNED_TRANSPORT_CERT" 86400

  jq -n \
    --arg op "$op" \
    --argjson deliver_sites "$deliver_sites" \
    --argjson version "$version" \
    --argjson base_ver "$base_ver" \
    --arg source "$source" \
    --arg profile "$profile" \
    --arg comment "$comment" \
    --arg owner_cert "$PINNED_OWNER_CERT" \
    --arg recip_cert "$PINNED_TRANSPORT_CERT" \
    --argjson cand_run "$cand_run_json" \
    --argjson cand_attempt "$cand_attempt" \
    --argjson cand_apk_sha "$cand_apk_sha" \
    --arg payload "$payload" \
    --argjson cand_cipher_sha "$cand_cipher_sha" \
    --argjson pre_run "$pre_run" \
    --argjson pre_attempt "$pre_attempt" \
    --argjson signed_sha "$signed_sha" \
    --argjson val_run "$val_run" \
    --argjson val_attempt "$val_attempt" \
    --arg base_source "$base_source" \
    --arg base_sha "$base_sha" \
    --argjson base_bytes "$base_bytes" \
    --argjson base_run "$base_run" \
    --argjson base_attempt "$base_attempt" \
    --argjson base_commit "$base_commit" \
    --argjson base_cipher "$base_cipher" \
    '{
      schema: "convoy-lean-delivery-v1",
      operation: $op,
      deliver_sites: $deliver_sites,
      version_code: $version,
      base_version_code: $base_ver,
      version_name: "0.7.7-outdoor",
      package: "com.example.convoy_mesh.outdoor",
      source_sha: $source,
      profile: $profile,
      cloud_mode: (if $profile == "private-p9-eu-330212" then "p9-eu-330212" else "cloud-off" end),
      owner_authorized: true,
      owner_approval_comment: $comment,
      expected_owner_cert_sha256: $owner_cert,
      transport_recipient_sha256: $recip_cert,
      candidate_run: $cand_run,
      candidate_attempt: $cand_attempt,
      candidate_apk_sha256: $cand_apk_sha,
      expected_payload_sha256: $payload,
      candidate_ciphertext_sha256: $cand_cipher_sha,
      signed_preupgrade_run: $pre_run,
      signed_preupgrade_attempt: $pre_attempt,
      signed_apk_sha256: $signed_sha,
      validated_run: $val_run,
      validated_attempt: $val_attempt,
      base_source: $base_source,
      base_apk_sha256: $base_sha,
      base_apk_bytes: $base_bytes,
      base_validated_run: $base_run,
      base_validated_attempt: $base_attempt,
      base_encrypted_commit: $base_commit,
      base_ciphertext_sha256: $base_cipher
    }' > "$out"
  printf 'Wrote delivery request (%s) to %s\n' "$op" "$out"
}

load_and_verify_recipient_private_key() {
  local out_key=$1 expected_der_sha=${2:-$PINNED_TRANSPORT_CERT}
  : "${WIFI23_RECIPIENT_PEM:?Protected CONVOY_WIFI23_RECIPIENT_PEM secret required}"
  printf '%s\n' "$WIFI23_RECIPIENT_PEM" > "$out_key"
  chmod 600 "$out_key"
  local actual_sha
  actual_sha=$(openssl x509 -in "$out_key" -outform DER 2>/dev/null | sha256sum | awk '{print $1}') ||
    die "Protected recipient PEM does not contain a valid X.509 certificate"
  [[ "$actual_sha" == "$expected_der_sha" ]] ||
    die "Protected recipient PEM DER SHA-256 mismatch"
  openssl x509 -in "$out_key" -checkend 3600 -noout >/dev/null 2>&1 ||
    die "Protected recipient PEM X.509 certificate is expired or expiring within 1 hour"
}

check_sites_lease_preflight() (
  version=$1 source=$2 min_ttl=$3 budget=${CONVOY_SITES_LEASE_BUDGET:-90}
  lease_tmp=$(mktemp "${RUNNER_TEMP:-/tmp}/convoy-lease-check.XXXXXX")
  trap 'rm -f -- "$lease_tmp"' EXIT
  deadline=$((SECONDS + budget))
  while :; do
    if timeout 15 gh api -H 'Accept: application/vnd.github.raw+json' \
        "repos/$EXPECTED_REPO/contents/.github/convoy-beta-sites-lease.json?ref=$EXPECTED_BRANCH" \
        > "$lease_tmp" 2>/dev/null &&
      jq -e --arg run "${GITHUB_RUN_ID:?}" --arg attempt "${GITHUB_RUN_ATTEMPT:?}" \
        --arg source "$source" --argjson version "$version" --argjson min_ttl "$min_ttl" '
        .run == $run and .attempt == $attempt and .source_sha == $source and .version_code == $version and
        (.wrapped_token | type == "string" and length > 0) and
        (.expires_at | type == "number") and .expires_at > (now + $min_ttl)
      ' "$lease_tmp" >/dev/null 2>&1; then
      exit 0
    fi
    (( SECONDS + 5 < deadline )) || break
    sleep 5
  done
  die "Fresh Sites transport lease (.github/convoy-beta-sites-lease.json) unavailable or expired for run ${GITHUB_RUN_ID}/${GITHUB_RUN_ATTEMPT} +${version}"
)

# Only a later upgrade failure can leave usable pre-upgrade evidence.
checkpoint_steps() {
  local run=$1 attempt=$2 phase=$3
  gh api "repos/$EXPECTED_REPO/actions/runs/$run/attempts/$attempt/jobs" |
    jq -e --arg phase "$phase" '
      def passed($name): [.steps[] | select(.name == $name)] |
        length == 1 and .[0].status == "completed" and .[0].conclusion == "success";
      .jobs | length == 1 and (.[0] |
        .name == "protected-delivery" and .status == "completed" and
        passed("Preflight delivery contract, authority, candidate and baseline custody") and
        if $phase == "signed" then
          (.conclusion == "success" or .conclusion == "failure") and
          passed("Sign exact tested candidate with pinned owner certificate") and
          passed("Preserve encrypted signed pre-upgrade checkpoint")
        else
          .conclusion == "success" and
          passed("Recover verified baseline and prepare signed upgrade inputs") and
          passed("Enable KVM and start SDK ADB server") and
          (passed("Require signed in-place update on Android 35") or
           (passed("Classify signed upgrade failure") and passed("Recover signed upgrade on a fresh Android 35 emulator"))) and
          passed("Require verified signed upgrade outcome") and
          passed("Finalize and seal validated distributable APK and provenance") and
          passed("Preserve encrypted validated APK custody") and
          passed("Upload plaintext provenance receipt only")
        end)
    ' >/dev/null || die "Missing successful $phase evidence in $run/$attempt"
}

# Transport accepts only the evidence derived from the exact protected
# signing request, even after an independent upgrade-only recovery.
verify_transport_parent() {
  local req=$1 receipt=$2 parent=$3 run attempt head
  run=$(jq -er '.signing_run | strings | select(test("^[1-9][0-9]*$"))' "$receipt")
  attempt=$(jq -er '.attempt | strings | select(test("^[1-9][0-9]*$"))' "$receipt")
  head=$(gh api "repos/$EXPECTED_REPO/actions/runs/$run/attempts/$attempt" |
    jq -er --arg branch "$EXPECTED_BRANCH" --argjson run "$run" --argjson attempt "$attempt" '
      select(.id == $run and .run_attempt == $attempt and .head_branch == $branch and
             .path == ".github/workflows/convoy-beta-delivery.yml" and .event == "push" and
             .status == "completed" and (.conclusion == "success" or .conclusion == "failure"))
      | .head_sha | strings | select(test("^[0-9a-f]{40}$"))') || die "Unverified signing head"
  checkpoint_steps "$run" "$attempt" signed
  gh api -H 'Accept: application/vnd.github.raw+json' \
    "repos/$EXPECTED_REPO/contents/.github/convoy-beta-delivery-request.json?ref=$head" >"$parent"
  python3 -I "$SCRIPT_DIR/convoy_lean_handoff.py" verify "$parent" "$receipt" "$req"
}

# Do not create request.json (required by deliver-sites) until after the
# protected wait, receipt verification AND the existing scoped lease check.
cmd_await_transport() {
  local stage_dir="${RUNNER_TEMP:?}/convoy-lean-delivery"
  local checked="$stage_dir/transport.checked.json"
  cmp -s "$checked" "$REPO_ROOT/.github/convoy-beta-transport-request.json" || die "Changed handoff"
  check_sites_lease_preflight "$(jq -er '.version_code' "$checked")" "$(jq -er '.source_sha' "$checked")" 150
  mv -- "$checked" "$stage_dir/request.json"
}

cmd_gate_delivery() {
  local lane=${2:-legacy} output=request.json
  local req=${1:-$REPO_ROOT/.github/convoy-beta-delivery-request.json}
  local stage_dir="${RUNNER_TEMP:?}/convoy-lean-delivery"
  rm -rf -- "$stage_dir"
  mkdir -p "$stage_dir"
  [[ -f "$req" ]] || die "Delivery request missing: $req"
  test "${GITHUB_REPOSITORY:?}" = "$EXPECTED_REPO" || die "Unexpected GITHUB_REPOSITORY"
  test "${GITHUB_REF_NAME:?}" = "$EXPECTED_BRANCH" || die "Unexpected GITHUB_REF_NAME"

  local op
  op=$(jq -er '
    select(
      .schema == "convoy-lean-delivery-v1" and
      (.operation == "sign-only" or .operation == "sign-and-upgrade" or .operation == "upgrade-only" or .operation == "deliver-sites") and
      .deliver_sites == false and
      .version_name == "0.7.7-outdoor" and
      .package == "com.example.convoy_mesh.outdoor" and
      (.cloud_mode | type == "string") and
      .owner_authorized == true and
      (.version_code | type == "number" and (. >= 43) and (. == floor)) and
      (.base_version_code | type == "number" and (. >= 41) and (. == floor)) and
      (.version_code > .base_version_code) and
      (.profile == "private-p9-cloud-off" or .profile == "private-ble-cloud-off" or .profile == "private-p9-eu-330212") and
      (.source_sha | type == "string" and test("^[0-9a-f]{40}$")) and
      (.expected_payload_sha256 | type == "string" and test("^[0-9a-f]{64}$")) and
      (.owner_approval_comment | type == "string" and test("^[1-9][0-9]*$")) and
      (.expected_owner_cert_sha256 | type == "string" and test("^[0-9a-f]{64}$")) and
      (.transport_recipient_sha256 | type == "string" and test("^[0-9a-f]{64}$")) and
      (.base_apk_sha256 | type == "string" and test("^[0-9a-f]{64}$")) and
      (.base_apk_bytes | type == "number" and (. > 0) and (. == floor))
    ) | .operation' "$req") || die "Invalid delivery request schema or unauthorized fields in $req"

  if [[ "$lane" == transport ]]; then
    [[ "$op" == deliver-sites ]] || die "Transport cannot sign or upgrade"
    output=transport.checked.json
  fi

  local version base_ver source profile payload comment owner_cert recip_cert base_source base_sha base_bytes
  version=$(jq -er '.version_code' "$req")
  base_ver=$(jq -er '.base_version_code' "$req")
  source=$(jq -er '.source_sha' "$req")
  profile=$(jq -er '.profile' "$req")
  local mode
  mode=$(cloud_mode_for "$profile" "$version")
  [[ "$(jq -er '.cloud_mode' "$req")" == "$mode" ]] || die "Profile/cloud mode mismatch"
  payload=$(jq -er '.expected_payload_sha256' "$req")
  comment=$(jq -er '.owner_approval_comment' "$req")
  owner_cert=$(jq -er '.expected_owner_cert_sha256' "$req")
  recip_cert=$(jq -er '.transport_recipient_sha256' "$req")
  base_source=$(jq -er '.base_source' "$req")
  base_sha=$(jq -er '.base_apk_sha256' "$req")
  base_bytes=$(jq -er '.base_apk_bytes' "$req")

  [[ "$owner_cert" == "$PINNED_OWNER_CERT" ]] || die "Unexpected owner certificate SHA-256"
  [[ "$recip_cert" == "$PINNED_TRANSPORT_CERT" ]] || die "Unexpected transport recipient SHA-256"
  verify_transport_cert_file "$TRANSPORT_CERT_PEM" "$recip_cert" 86400

  local expected_approval
  expected_approval=$(approval_line_for "$version" "$profile" "$source" "$payload")
  gh api "repos/$EXPECTED_REPO/issues/comments/$comment" |
    jq -e --arg issue "https://api.github.com/repos/$EXPECTED_REPO/issues/10" --arg approval "$expected_approval" '
      .issue_url == $issue and .user.login == "Arduino89" and
      has("performed_via_github_app") and .performed_via_github_app == null and
      (.body | gsub("\r"; "") | split("\n") | index($approval) != null)
    ' >/dev/null || die "Owner personal PR #10 approval comment #$comment missing or does not match exact line: $expected_approval"

  local need_sign=false need_upgrade=false need_deliver=false
  case "$op" in
    sign-only) need_sign=true ;;
    sign-and-upgrade) need_sign=true; need_upgrade=true ;;
    upgrade-only) need_upgrade=true ;;
    deliver-sites) need_deliver=true ;;
  esac

  if [[ "$need_sign" == true ]]; then
    local cand_run cand_attempt cand_apk_sha cand_cipher_sha
    cand_run=$(jq -er '.candidate_run | strings | select(test("^[1-9][0-9]*$"))' "$req") || die "candidate_run required"
    cand_attempt=$(jq -er '.candidate_attempt | numbers | select(. >= 1 and . == floor)' "$req") || die "candidate_attempt required"
    cand_apk_sha=$(jq -er '.candidate_apk_sha256 | strings | select(test("^[0-9a-f]{64}$"))' "$req") || die "candidate_apk_sha256 required"
    cand_cipher_sha=$(jq -er '.candidate_ciphertext_sha256 | strings | select(test("^[0-9a-f]{64}$"))' "$req") || die "candidate_ciphertext_sha256 required"

    gh api "repos/$EXPECTED_REPO/actions/runs/$cand_run" |
      jq -e --arg branch "$EXPECTED_BRANCH" --argjson run_id "$cand_run" --argjson att "$cand_attempt" '
        .id == $run_id and .run_attempt == $att and .head_branch == $branch and
        .status == "completed" and .conclusion == "success" and
        .path == ".github/workflows/convoy-beta-candidate.yml"
      ' >/dev/null || die "Candidate run $cand_run/$cand_attempt is not a successful convoy-beta-candidate.yml run on $EXPECTED_BRANCH"

    gh api "repos/$EXPECTED_REPO/actions/runs/$cand_run/attempts/$cand_attempt/jobs" |
      jq -e '
        all(.jobs[]; .status == "completed" and .conclusion == "success") and
        ([.jobs[].name] | sort) ==
          ["invite-methodchannel-api35", "release-candidate"] and
        any(.jobs[]; .name == "release-candidate" and
          (([
            "Preflight candidate contract",
            "Verify candidate source checkout against contract",
            "Install Flutter dependencies",
            "Run Flutter unit tests",
            "Run Flutter analyzer",
            "Build universal Release candidate",
            "Run Kotlin native session tests",
            "Require verified Outdoor Release smoke outcome",
            "Seal verified Release candidate",
            "Upload encrypted Release candidate"
          ] - [.steps[] | select(.status == "completed" and .conclusion == "success") | .name]) | length == 0)) and
        any(.jobs[]; .name == "invite-methodchannel-api35" and
          (([
            "Preflight candidate contract",
            "Build isolated Android invite harness",
            "Require verified MethodChannel invite smoke outcome"
          ] - [.steps[] | select(.status == "completed" and .conclusion == "success") | .name]) | length == 0))
      ' >/dev/null || die "Candidate run $cand_run/$cand_attempt lacks required green jobs/steps"

    local cand_art_name="convoy-beta${version}-candidate-encrypted"
    gh api "repos/$EXPECTED_REPO/actions/runs/$cand_run/artifacts" |
      jq -e --arg name "$cand_art_name" '
        ([.artifacts[] | select(.name == $name)] | length == 1) and
        any(.artifacts[]; .name == $name and .expired == false and .size_in_bytes > 0)
      ' >/dev/null || die "Encrypted candidate artifact $cand_art_name missing or expired on run $cand_run"

    gh run download "$cand_run" --repo "$EXPECTED_REPO" --name "$cand_art_name" --dir "$stage_dir/candidate"
    jq -e \
      --arg mode "$mode" --arg source "$source" --arg run "$cand_run" --argjson att "$cand_attempt" \
      --arg profile "$profile" --argjson ver "$version" \
      --arg apk_sha "$cand_apk_sha" --arg payload "$payload" \
      --arg cipher "$cand_cipher_sha" --arg recip "$recip_cert" '
      .schema == "convoy-lean-candidate-receipt-v1" and
      .stage == "candidate_tested" and .distributable == false and .owner_signed == false and
      .source_sha == $source and .candidate_run == $run and .candidate_attempt == $att and
      .package == "com.example.convoy_mesh.outdoor" and .version_name == "0.7.7-outdoor" and
      .version_code == $ver and .profile == $profile and .cloud_mode == $mode and
      .shared_outing_enabled == ($profile != "private-ble-cloud-off") and
      .apk_sha256 == $apk_sha and .payload_sha256 == $payload and
      .ciphertext_sha256 == $cipher and .recipient_certificate_sha256 == $recip and .smoke_api == 35
    ' "$stage_dir/candidate/candidate-receipt.json" >/dev/null || die "Candidate receipt failed validation"
    printf '%s  %s\n' "$cand_cipher_sha" "$stage_dir/candidate/candidate-release.apk.cms" | sha256sum --check - >/dev/null ||
      die "Candidate ciphertext SHA-256 mismatch"
  fi

  if [[ "$op" == "upgrade-only" ]]; then
    local pre_run pre_attempt signed_sha pre_art_name
    pre_run=$(jq -er '.signed_preupgrade_run | strings | select(test("^[1-9][0-9]*$"))' "$req") || die "signed_preupgrade_run required for upgrade-only"
    pre_attempt=$(jq -er '.signed_preupgrade_attempt | numbers | select(. >= 1 and . == floor)' "$req") || die "signed_preupgrade_attempt required"
    signed_sha=$(jq -er '.signed_apk_sha256 | strings | select(test("^[0-9a-f]{64}$"))' "$req") || die "signed_apk_sha256 required for upgrade-only"
    pre_art_name="convoy-beta${version}-signed-preupgrade-encrypted"

    gh api "repos/$EXPECTED_REPO/actions/runs/$pre_run" |
      jq -e --arg branch "$EXPECTED_BRANCH" --argjson run_id "$pre_run" --argjson att "$pre_attempt" '
        .id == $run_id and .run_attempt == $att and .head_branch == $branch and
        .status == "completed" and (.conclusion == "success" or .conclusion == "failure") and
        .path == ".github/workflows/convoy-beta-delivery.yml"
      ' >/dev/null || die "Invalid signed_preupgrade_run $pre_run"

    checkpoint_steps "$pre_run" "$pre_attempt" signed
    gh api "repos/$EXPECTED_REPO/actions/runs/$pre_run/artifacts" |
      jq -e --arg name "$pre_art_name" '
        ([.artifacts[] | select(.name == $name)] | length == 1) and
        any(.artifacts[]; .name == $name and .expired == false and .size_in_bytes > 0)
      ' >/dev/null || die "Pre-upgrade signed artifact $pre_art_name missing or expired on run $pre_run"

    gh run download "$pre_run" --repo "$EXPECTED_REPO" --name "$pre_art_name" --dir "$stage_dir/preupgrade"
    local pre_cipher
    pre_cipher=$(jq -er --arg run "$pre_run" --arg attempt "$pre_attempt" \
      --arg mode "$mode" --arg source "$source" --arg profile "$profile" --argjson ver "$version" \
      --arg sha "$signed_sha" --arg payload "$payload" --arg cert "$owner_cert" \
      --arg comment "$comment" --arg recip "$recip_cert" '
      select(
        .signing_run == $run and .signing_attempt == $attempt and
        .schema == "convoy-lean-preupgrade-receipt-v1" and
        .stage == "signed_unvalidated" and .distributable == false and .upgrade_verified == false and
        .source_sha == $source and .version_code == $ver and .profile == $profile and
        .package == "com.example.convoy_mesh.outdoor" and .cloud_gate_mode == $mode and
        .cloud_gate_comment == $comment and .certificate_sha256 == $cert and
        .apk_sha256 == $sha and .payload_sha256 == $payload and
        .recipient_certificate_sha256 == $recip
      ) | .ciphertext_sha256 | strings | select(test("^[0-9a-f]{64}$"))
    ' "$stage_dir/preupgrade/signed-preupgrade-receipt.json") || die "Pre-upgrade receipt invalid or tampered"
    printf '%s  %s\n' "$pre_cipher" "$stage_dir/preupgrade/Convoy-Outdoor-Beta-${version}.apk.cms" | sha256sum --check - >/dev/null ||
      die "Pre-upgrade ciphertext SHA-256 mismatch"
  fi

  if [[ "$need_upgrade" == true ]]; then
    case "$base_source" in
      artifact)
        local base_run base_attempt base_art_name
        base_run=$(jq -er '.base_validated_run | strings | select(test("^[1-9][0-9]*$"))' "$req") || die "base_validated_run required for base_source=artifact"
        base_attempt=$(jq -er '.base_validated_attempt | numbers | select(. >= 1 and . == floor)' "$req") || die "base_validated_attempt required"
        base_art_name="convoy-beta${base_ver}-validated-encrypted"
        gh api "repos/$EXPECTED_REPO/actions/runs/$base_run" |
          jq -e --arg branch "$EXPECTED_BRANCH" --argjson run_id "$base_run" --argjson att "$base_attempt" '
            .id == $run_id and .run_attempt == $att and .head_branch == $branch and
            .status == "completed" and .conclusion == "success" and
            .path == ".github/workflows/convoy-beta-delivery.yml"
          ' >/dev/null || die "Baseline run $base_run/$base_attempt invalid"
        checkpoint_steps "$base_run" "$base_attempt" validated
        gh api "repos/$EXPECTED_REPO/actions/runs/$base_run/artifacts" |
          jq -e --arg name "$base_art_name" '
            ([.artifacts[] | select(.name == $name)] | length == 1) and
            any(.artifacts[]; .name == $name and .expired == false and .size_in_bytes > 0)
          ' >/dev/null || die "Baseline artifact $base_art_name missing or expired (>90d). Use 'convoy_lean_delivery.sh seal-baseline' and base_source='git-ref'."
        gh run download "$base_run" --repo "$EXPECTED_REPO" --name "$base_art_name" --dir "$stage_dir/base-artifact"
        local base_cipher
        base_cipher=$(jq -er --arg run "$base_run" --arg attempt "$base_attempt" \
          --argjson bver "$base_ver" --arg bsha "$base_sha" --argjson bbytes "$base_bytes" --arg cert "$owner_cert" '
          select(
        .upgrade_run == $run and .upgrade_attempt == $attempt and
            .stage == "validated_distributable" and .distributable == true and .upgrade_verified == true and
            .package == "com.example.convoy_mesh.outdoor" and .version_code == $bver and
            .apk_sha256 == $bsha and .apk_bytes == $bbytes and .certificate_sha256 == $cert
          ) | .ciphertext_sha256 | strings | select(test("^[0-9a-f]{64}$"))
        ' "$stage_dir/base-artifact/signed-${base_ver}-receipt.json") || die "Baseline validated receipt invalid"
        printf '%s  %s\n' "$base_cipher" "$stage_dir/base-artifact/Convoy-Outdoor-Beta-${base_ver}.apk.cms" | sha256sum --check - >/dev/null ||
          die "Baseline artifact ciphertext SHA-256 mismatch"
        ;;
      git-ref)
        local bcommit bcipher git_remote
        bcommit=$(jq -er '.base_encrypted_commit | strings | select(test("^[0-9a-f]{40}$"))' "$req") || die "base_encrypted_commit required for base_source=git-ref"
        bcipher=$(jq -er '.base_ciphertext_sha256 | strings | select(test("^[0-9a-f]{64}$"))' "$req") || die "base_ciphertext_sha256 required for base_source=git-ref"
        git_remote=https://github.com/Arduino89/convoy-mesh.git
        mkdir -p "$stage_dir/base-git"
        git -C "$stage_dir/base-git" init --quiet
        git -C "$stage_dir/base-git" fetch --quiet --no-tags --depth 1 "$git_remote" "$bcommit" ||
          die "Cannot fetch encrypted baseline commit $bcommit from $git_remote"
        test "$(git -C "$stage_dir/base-git" rev-parse FETCH_HEAD)" = "$bcommit" ||
          die "Fetched baseline commit SHA mismatch"
        git -C "$stage_dir/base-git" show "FETCH_HEAD:baseline-manifest.json" > "$stage_dir/base-git/baseline-manifest.json"
        jq -e \
          --argjson bver "$base_ver" --arg bsha "$base_sha" --argjson bbytes "$base_bytes" \
          --arg bcipher "$bcipher" --arg cert "$owner_cert" --arg recip "$recip_cert" '
          .schema == "convoy-lean-encrypted-baseline-v1" and
          .package == "com.example.convoy_mesh.outdoor" and .version_code == $bver and
          .certificate_sha256 == $cert and .apk_sha256 == $bsha and .apk_bytes == $bbytes and
          .ciphertext_sha256 == $bcipher and .recipient_certificate_sha256 == $recip and
          (.parts | type == "array" and length >= 1)
        ' "$stage_dir/base-git/baseline-manifest.json" >/dev/null || die "Encrypted baseline manifest invalid"
        local part_name part_sha
        : > "$stage_dir/base-git/base.apk.cms"
        while IFS=: read -r part_name part_sha; do
          [[ "$part_name" =~ ^part-[0-9]{2}$ ]] || die "Unsafe baseline part name: $part_name"
          git -C "$stage_dir/base-git" show "FETCH_HEAD:$part_name" > "$stage_dir/base-git/$part_name"
          printf '%s  %s\n' "$part_sha" "$stage_dir/base-git/$part_name" | sha256sum --check - >/dev/null ||
            die "Baseline part SHA-256 mismatch: $part_name"
          cat "$stage_dir/base-git/$part_name" >> "$stage_dir/base-git/base.apk.cms"
          rm -f -- "$stage_dir/base-git/$part_name"
        done < <(jq -er '.parts[] | "\(.name):\(.sha256)"' "$stage_dir/base-git/baseline-manifest.json")
        printf '%s  %s\n' "$bcipher" "$stage_dir/base-git/base.apk.cms" | sha256sum --check - >/dev/null ||
          die "Reassembled baseline ciphertext SHA-256 mismatch"
        ;;
      sites)
        check_sites_lease_preflight "$version" "$source" 480
        ;;
      *)
        die "Unsupported base_source: $base_source"
        ;;
    esac
  fi

  if [[ "$op" == "deliver-sites" ]]; then
    local val_run val_attempt signed_sha val_art_name
    val_run=$(jq -er '.validated_run | strings | select(test("^[1-9][0-9]*$"))' "$req") || die "validated_run required for deliver-sites"
    val_attempt=$(jq -er '.validated_attempt | numbers | select(. >= 1 and . == floor)' "$req") || die "validated_attempt required"
    signed_sha=$(jq -er '.signed_apk_sha256 | strings | select(test("^[0-9a-f]{64}$"))' "$req") || die "signed_apk_sha256 required for deliver-sites"
    val_art_name="convoy-beta${version}-validated-encrypted"

    gh api "repos/$EXPECTED_REPO/actions/runs/$val_run" |
      jq -e --arg branch "$EXPECTED_BRANCH" --argjson run_id "$val_run" --argjson att "$val_attempt" '
        .id == $run_id and .run_attempt == $att and .head_branch == $branch and
        .status == "completed" and .conclusion == "success" and
        .path == ".github/workflows/convoy-beta-delivery.yml"
      ' >/dev/null || die "Validated run $val_run/$val_attempt is not a successful convoy-beta-delivery.yml run"

    checkpoint_steps "$val_run" "$val_attempt" validated
    gh api "repos/$EXPECTED_REPO/actions/runs/$val_run/artifacts" |
      jq -e --arg name "$val_art_name" '
        ([.artifacts[] | select(.name == $name)] | length == 1) and
        any(.artifacts[]; .name == $name and .expired == false and .size_in_bytes > 0)
      ' >/dev/null || die "Validated encrypted artifact $val_art_name missing or expired on run $val_run"

    gh run download "$val_run" --repo "$EXPECTED_REPO" --name "$val_art_name" --dir "$stage_dir/validated"
    local val_cipher
    val_cipher=$(jq -er --arg run "$val_run" --arg attempt "$val_attempt" \
      --arg mode "$mode" --arg source "$source" --arg profile "$profile" --argjson ver "$version" \
      --argjson bver "$base_ver" --arg bsha "$base_sha" \
      --arg sha "$signed_sha" --arg payload "$payload" --arg cert "$owner_cert" \
      --arg comment "$comment" '
      select(
        .upgrade_run == $run and .upgrade_attempt == $attempt and
        .schema == "convoy-lean-validated-receipt-v1" and
        .stage == "validated_distributable" and .distributable == true and .upgrade_verified == true and
        .source_sha == $source and .version_code == $ver and .base_version_code == $bver and
        .base_apk_sha256 == $bsha and .profile == $profile and
        .package == "com.example.convoy_mesh.outdoor" and .cloud_gate_mode == $mode and
        .cloud_gate_comment == $comment and .certificate_sha256 == $cert and
        .apk_sha256 == $sha and .payload_sha256 == $payload and
        .upgrade_api == 35 and .downgrade_rejected == true and
        .shared_outing_enabled == ($profile != "private-ble-cloud-off") and
      .diagnostics_cloud_available == ($mode == "p9-eu-330212") and .legacy_cloud_configured == false and
        .upgrade_egress_denied == true
      ) | .ciphertext_sha256 | strings | select(test("^[0-9a-f]{64}$"))
    ' "$stage_dir/validated/signed-${version}-receipt.json") ||
      die "Refusing delivery: receipt is missing, tampered, or NOT in validated_distributable state"
    printf '%s  %s\n' "$val_cipher" "$stage_dir/validated/Convoy-Outdoor-Beta-${version}.apk.cms" | sha256sum --check - >/dev/null ||
      die "Validated ciphertext SHA-256 mismatch"
  fi

  if [[ "$need_deliver" == true ]]; then
    if [[ "$lane" == transport ]]; then
      verify_transport_parent "$req" "$stage_dir/validated/signed-$version-receipt.json" "$stage_dir/sign-request.json"
    else
      check_sites_lease_preflight "$version" "$source" 150
    fi
  fi

  local shared_outing=false
  if [[ "$profile" != "private-ble-cloud-off" ]]; then shared_outing=true; fi
  cp -- "$req" "$stage_dir/$output"
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
      printf 'operation=%s\n' "$op"
      if [[ "$mode" == p9-eu-330212 ]]; then echo cloud_off=false; else echo cloud_off=true; fi
      printf 'need_sign=%s\n' "$need_sign"
      printf 'need_upgrade=%s\n' "$need_upgrade"
      printf 'need_deliver=%s\n' "$need_deliver"
      printf 'version_code=%s\n' "$version"
      printf 'base_version_code=%s\n' "$base_ver"
      printf 'source_sha=%s\n' "$source"
      printf 'profile=%s\n' "$profile"
      printf 'shared_outing=%s\n' "$shared_outing"
    } >> "$GITHUB_OUTPUT"
  fi
}

cmd_sign_candidate() {
  local stage_dir="${RUNNER_TEMP:?}/convoy-lean-delivery"
  local req="$stage_dir/request.json"
  [[ -f "$req" ]] || die "Run gate-delivery before sign-candidate"
  : "${KEYSTORE_BASE64:?}" "${KEYSTORE_PASSWORD:?}"

  local version source profile payload comment owner_cert recip_cert cand_apk_sha cand_run cand_attempt
  version=$(jq -er '.version_code' "$req")
  source=$(jq -er '.source_sha' "$req")
  profile=$(jq -er '.profile' "$req")
  local mode
  mode=$(cloud_mode_for "$profile" "$version")
  [[ "$(jq -er '.cloud_mode' "$req")" == "$mode" ]] || die "Profile/cloud mode mismatch"
  payload=$(jq -er '.expected_payload_sha256' "$req")
  comment=$(jq -er '.owner_approval_comment' "$req")
  owner_cert=$(jq -er '.expected_owner_cert_sha256' "$req")
  recip_cert=$(jq -er '.transport_recipient_sha256' "$req")
  cand_apk_sha=$(jq -er '.candidate_apk_sha256' "$req")
  cand_run=$(jq -er '.candidate_run' "$req")
  cand_attempt=$(jq -er '.candidate_attempt' "$req")
  verify_transport_cert_file "$TRANSPORT_CERT_PEM" "$recip_cert" 86400

  local work _cleanup
  work=$(mktemp -d "$RUNNER_TEMP/convoy-sign.XXXXXX")
  printf -v _cleanup 'rm -rf -- %q' "$work"
  trap "$_cleanup" EXIT

  load_and_verify_recipient_private_key "$work/recipient.pem" "$recip_cert"
  unset WIFI23_RECIPIENT_PEM
  openssl cms -decrypt -binary -inform DER \
    -in "$stage_dir/candidate/candidate-release.apk.cms" \
    -recip "$work/recipient.pem" -inkey "$work/recipient.pem" \
    -out "$work/candidate-input.apk"
  rm -f -- "$work/recipient.pem"

  printf '%s  %s\n' "$cand_apk_sha" "$work/candidate-input.apk" | sha256sum --check - >/dev/null ||
    die "Decrypted candidate APK SHA-256 mismatch"
  python3 "$REPO_ROOT/tools/apk_payload_sha256.py" --verify-input "$work/candidate-input.apk" "$payload"
  verify_apk_identity_and_cert "$work/candidate-input.apk" "com.example.convoy_mesh.outdoor" "$version" "0.7.7-outdoor" ""

  printf '%s' "$KEYSTORE_BASE64" | base64 --decode > "$work/owner.p12"
  unset KEYSTORE_BASE64
  keytool -exportcert -keystore "$work/owner.p12" -storetype PKCS12 -alias convoy-beta \
    -storepass:env KEYSTORE_PASSWORD -file "$work/owner.der" >/dev/null 2>&1
  printf '%s  %s\n' "$owner_cert" "$work/owner.der" | sha256sum --check - >/dev/null ||
    die "Owner keystore certificate SHA-256 mismatch"

  local bt signed_apk
  bt=$(find_build_tools)
  signed_apk="$stage_dir/Convoy-Outdoor-Beta-${version}.apk"
  "$bt/apksigner" sign --ks "$work/owner.p12" --ks-type PKCS12 --ks-key-alias convoy-beta \
    --ks-pass env:KEYSTORE_PASSWORD --key-pass env:KEYSTORE_PASSWORD \
    --out "$signed_apk" "$work/candidate-input.apk"
  rm -f -- "$work/owner.p12" "$work/owner.der"
  unset KEYSTORE_PASSWORD

  python3 "$REPO_ROOT/tools/apk_payload_sha256.py" --verify-signed "$work/candidate-input.apk" "$signed_apk" "$payload"
  verify_apk_identity_and_cert "$signed_apk" "com.example.convoy_mesh.outdoor" "$version" "0.7.7-outdoor" "$owner_cert"
  sha256sum "$signed_apk" > "$stage_dir/signed-${version}.sha256"

  local out_pre=${1:-$stage_dir/preupgrade-out}
  mkdir -p "$out_pre"
  openssl cms -encrypt -binary -aes-256-gcm -outform DER \
    -in "$signed_apk" -out "$out_pre/Convoy-Outdoor-Beta-${version}.apk.cms" "$TRANSPORT_CERT_PEM"
  local signed_sha signed_bytes cipher_sha
  signed_sha=$(awk '{print $1}' "$stage_dir/signed-${version}.sha256")
  signed_bytes=$(stat -c%s "$signed_apk")
  cipher_sha=$(sha256sum "$out_pre/Convoy-Outdoor-Beta-${version}.apk.cms" | awk '{print $1}')

  jq -n \
    --arg source "$source" \
    --arg cand_run "$cand_run" --argjson cand_attempt "$cand_attempt" \
    --arg run "${GITHUB_RUN_ID:?}" --arg attempt "${GITHUB_RUN_ATTEMPT:?}" \
    --arg profile "$profile" --arg comment "$comment" \
    --argjson version "$version" --arg cert "$owner_cert" \
    --arg pre_sign "$cand_apk_sha" --arg payload "$payload" \
    --arg sha "$signed_sha" --argjson bytes "$signed_bytes" \
    --arg cipher "$cipher_sha" --arg recip "$recip_cert" \
    '{
      schema: "convoy-lean-preupgrade-receipt-v1",
      stage: "signed_unvalidated",
      distributable: false,
      upgrade_verified: false,
      source_sha: $source,
      candidate_run: $cand_run,
      candidate_attempt: $cand_attempt,
      signing_run: $run,
      signing_attempt: $attempt,
      package: "com.example.convoy_mesh.outdoor",
      version_name: "0.7.7-outdoor",
      version_code: $version,
      profile: $profile,
      cloud_gate_mode: (if $profile == "private-p9-eu-330212" then "p9-eu-330212" else "cloud-off" end),
      cloud_gate_comment: $comment,
      build_type: "release",
      abis: ["arm64-v8a", "armeabi-v7a", "x86_64"],
      certificate_sha256: $cert,
      pre_sign_apk_sha256: $pre_sign,
      payload_sha256: $payload,
      apk_sha256: $sha,
      apk_bytes: $bytes,
      ciphertext_sha256: $cipher,
      recipient_certificate_sha256: $recip
    }' > "$out_pre/signed-preupgrade-receipt.json"
}

cmd_prepare_upgrade_inputs() {
  local stage_dir="${RUNNER_TEMP:?}/convoy-lean-delivery"
  local req="$stage_dir/request.json"
  [[ -f "$req" ]] || die "Run gate-delivery before prepare-upgrade-inputs"

  local op version base_ver base_source base_sha base_bytes owner_cert recip_cert payload
  op=$(jq -er '.operation' "$req")
  version=$(jq -er '.version_code' "$req")
  base_ver=$(jq -er '.base_version_code' "$req")
  base_source=$(jq -er '.base_source' "$req")
  base_sha=$(jq -er '.base_apk_sha256' "$req")
  base_bytes=$(jq -er '.base_apk_bytes' "$req")
  owner_cert=$(jq -er '.expected_owner_cert_sha256' "$req")
  recip_cert=$(jq -er '.transport_recipient_sha256' "$req")
  payload=$(jq -er '.expected_payload_sha256' "$req")

  local work _cleanup
  work=$(mktemp -d "$RUNNER_TEMP/convoy-upprep.XXXXXX")
  printf -v _cleanup 'rm -rf -- %q' "$work"
  trap "$_cleanup" EXIT
  load_and_verify_recipient_private_key "$work/recipient.pem" "$recip_cert"

  local signed_apk="$stage_dir/Convoy-Outdoor-Beta-${version}.apk"
  if [[ "$op" == "upgrade-only" ]]; then
    local expected_signed_sha
    expected_signed_sha=$(jq -er '.signed_apk_sha256' "$req")
    openssl cms -decrypt -binary -inform DER \
      -in "$stage_dir/preupgrade/Convoy-Outdoor-Beta-${version}.apk.cms" \
      -recip "$work/recipient.pem" -inkey "$work/recipient.pem" \
      -out "$signed_apk"
    printf '%s  %s\n' "$expected_signed_sha" "$signed_apk" | sha256sum --check - >/dev/null ||
      die "Decrypted pre-upgrade signed APK SHA-256 mismatch"
    python3 "$REPO_ROOT/tools/apk_payload_sha256.py" --verify-input "$signed_apk" "$payload"
    verify_apk_identity_and_cert "$signed_apk" "com.example.convoy_mesh.outdoor" "$version" "0.7.7-outdoor" "$owner_cert"
    sha256sum "$signed_apk" > "$stage_dir/signed-${version}.sha256"
  else
    [[ -f "$signed_apk" && -f "$stage_dir/signed-${version}.sha256" ]] ||
      die "Signed candidate missing before upgrade"
    (cd "$stage_dir" && sha256sum --check "signed-${version}.sha256" >/dev/null)
  fi

  local base_apk="$stage_dir/Convoy-Outdoor-Beta-${base_ver}.apk"
  case "$base_source" in
    artifact)
      openssl cms -decrypt -binary -inform DER \
        -in "$stage_dir/base-artifact/Convoy-Outdoor-Beta-${base_ver}.apk.cms" \
        -recip "$work/recipient.pem" -inkey "$work/recipient.pem" \
        -out "$base_apk"
      ;;
    git-ref)
      openssl cms -decrypt -binary -inform DER \
        -in "$stage_dir/base-git/base.apk.cms" \
        -recip "$work/recipient.pem" -inkey "$work/recipient.pem" \
        -out "$base_apk"
      ;;
    sites)
      local token lease_file="$work/lease.json"
      gh api -H 'Accept: application/vnd.github.raw+json' \
        "repos/$EXPECTED_REPO/contents/.github/convoy-beta-sites-lease.json?ref=$EXPECTED_BRANCH" > "$lease_file"
      jq -er '.wrapped_token' "$lease_file" | base64 --decode |
        openssl pkeyutl -decrypt -inkey "$work/recipient.pem" -pkeyopt rsa_padding_mode:oaep \
          -pkeyopt rsa_oaep_md:sha256 > "$work/token"
      token=$(cat "$work/token")
      [[ "$token" =~ ^[a-zA-Z0-9_-]+$ ]] || die "Invalid unwrapped Sites token"
      GIT_TERMINAL_PROMPT=0 GIT_CONFIG_COUNT=1 \
        GIT_CONFIG_KEY_0="http.$SITE_REMOTE.extraHeader" \
        GIT_CONFIG_VALUE_0="Authorization: Bearer $token" \
        git clone --quiet --depth 1 --branch main "$SITE_REMOTE" "$work/site"
      unset token
      rm -f -- "$work/token"
      cat "$work/site/dist/beta${base_ver}"-*/part-* > "$base_apk"
      ;;
  esac
  rm -f -- "$work/recipient.pem"
  unset WIFI23_RECIPIENT_PEM

  test "$(stat -c%s "$base_apk")" = "$base_bytes" || die "Recovered baseline byte size mismatch"
  printf '%s  %s\n' "$base_sha" "$base_apk" | sha256sum --check - >/dev/null ||
    die "Recovered baseline SHA-256 mismatch"
  verify_apk_identity_and_cert "$base_apk" "com.example.convoy_mesh.outdoor" "$base_ver" "0.7.7-outdoor" "$owner_cert"
}

cmd_finalize_validated() {
  local out_val=${1:?validated output dir required}
  local stage_dir="${RUNNER_TEMP:?}/convoy-lean-delivery"
  local req="$stage_dir/request.json"
  [[ -f "$req" ]] || die "Missing staged delivery request"

  local op version base_ver base_sha base_source source profile payload comment owner_cert recip_cert
  op=$(jq -er '.operation' "$req")
  version=$(jq -er '.version_code' "$req")
  base_ver=$(jq -er '.base_version_code' "$req")
  base_sha=$(jq -er '.base_apk_sha256' "$req")
  base_source=$(jq -er '.base_source' "$req")
  source=$(jq -er '.source_sha' "$req")
  profile=$(jq -er '.profile' "$req")
  local mode
  mode=$(cloud_mode_for "$profile" "$version")
  [[ "$(jq -er '.cloud_mode' "$req")" == "$mode" ]] || die "Profile/cloud mode mismatch"
  payload=$(jq -er '.expected_payload_sha256' "$req")
  comment=$(jq -er '.owner_approval_comment' "$req")
  owner_cert=$(jq -er '.expected_owner_cert_sha256' "$req")
  recip_cert=$(jq -er '.transport_recipient_sha256' "$req")
  verify_transport_cert_file "$TRANSPORT_CERT_PEM" "$recip_cert" 86400

  local shared_outing=false
  if [[ "$profile" != "private-ble-cloud-off" ]]; then shared_outing=true; fi

  grep -q '^PASS:' evidence/result.txt || die "Missing upgrade PASS marker"
  grep -Fxq 'GPS_POSITION_FLAG=true' evidence/wifi-position-flag.txt || die "Missing GPS_POSITION_FLAG=true"
  if [[ "$shared_outing" == true ]]; then
    grep -q '^PASS: P9 Release' emulator-artifacts/shared-outing.txt || die "Missing P9 shared-outing PASS evidence"
  fi
  grep -Fq INSTALL_FAILED_VERSION_DOWNGRADE evidence/downgrade.txt || die "Missing downgrade rejection evidence"
  local phase endpoint status
  for phase in reachable blocked-before blocked-after; do
    for endpoint in 127.0.0.1 ::1; do
      status=1
      if [[ "$phase" == reachable ]]; then status=0; fi
      grep -F "phase=$phase endpoint=$endpoint " probe-evidence/egress.txt |
        grep -Eq " app_uid=[0-9]+ connection_status=$status$" ||
        die "Missing egress proof for phase=$phase endpoint=$endpoint"
    done
  done
  local expected_diag=cloud_off
  if [[ "$mode" == p9-eu-330212 ]]; then expected_diag=p9_eu_330212; fi
  grep -Fxq "PRIVATE_DIAGNOSTICS=${expected_diag}_local_consent_preserved_egress_denied" evidence/private-diagnostics.txt ||
    die "Missing profile-specific consent preservation proof"

  local signed_apk="$stage_dir/Convoy-Outdoor-Beta-${version}.apk"
  (cd "$stage_dir" && sha256sum --check "signed-${version}.sha256" >/dev/null) ||
    die "Signed APK changed during upgrade check"
  python3 "$REPO_ROOT/tools/apk_payload_sha256.py" --verify-input "$signed_apk" "$payload"
  verify_apk_identity_and_cert "$signed_apk" "com.example.convoy_mesh.outdoor" "$version" "0.7.7-outdoor" "$owner_cert"

  local cand_run pre_sign signing_run signing_attempt
  if [[ "$op" == "upgrade-only" ]]; then
    cand_run=$(jq -er '.candidate_run' "$stage_dir/preupgrade/signed-preupgrade-receipt.json")
    pre_sign=$(jq -er '.pre_sign_apk_sha256' "$stage_dir/preupgrade/signed-preupgrade-receipt.json")
    signing_run=$(jq -er '.signing_run' "$stage_dir/preupgrade/signed-preupgrade-receipt.json")
    signing_attempt=$(jq -er '.signing_attempt' "$stage_dir/preupgrade/signed-preupgrade-receipt.json")
  else
    cand_run=$(jq -er '.candidate_run' "$req")
    pre_sign=$(jq -er '.candidate_apk_sha256' "$req")
    signing_run="${GITHUB_RUN_ID:?}"
    signing_attempt="${GITHUB_RUN_ATTEMPT:?}"
  fi

  mkdir -p "$out_val"
  openssl cms -encrypt -binary -aes-256-gcm -outform DER \
    -in "$signed_apk" -out "$out_val/Convoy-Outdoor-Beta-${version}.apk.cms" "$TRANSPORT_CERT_PEM"
  local signed_sha signed_bytes cipher_sha
  signed_sha=$(awk '{print $1}' "$stage_dir/signed-${version}.sha256")
  signed_bytes=$(stat -c%s "$signed_apk")
  cipher_sha=$(sha256sum "$out_val/Convoy-Outdoor-Beta-${version}.apk.cms" | awk '{print $1}')

  jq -n \
    --arg source "$source" --arg cand_run "$cand_run" \
    --arg signing_run "$signing_run" --arg signing_attempt "$signing_attempt" \
    --arg upgrade_run "${GITHUB_RUN_ID:?}" --arg upgrade_attempt "${GITHUB_RUN_ATTEMPT:?}" \
    --arg profile "$profile" --arg comment "$comment" \
    --argjson version "$version" --argjson base_ver "$base_ver" \
    --arg base_sha "$base_sha" --arg base_source "$base_source" \
    --arg cert "$owner_cert" --arg pre_sign "$pre_sign" --arg payload "$payload" \
    --arg sha "$signed_sha" --argjson bytes "$signed_bytes" \
    --arg cipher "$cipher_sha" --arg recip "$recip_cert" \
    --argjson shared "$shared_outing" \
    '{
      schema: "convoy-lean-validated-receipt-v1",
      stage: "validated_distributable",
      distributable: true,
      upgrade_verified: true,
      source_sha: $source,
      candidate_run: $cand_run,
      signing_run: $signing_run,
      attempt: $signing_attempt,
      upgrade_run: $upgrade_run,
      upgrade_attempt: $upgrade_attempt,
      package: "com.example.convoy_mesh.outdoor",
      version_name: "0.7.7-outdoor",
      version_code: $version,
      base_version_code: $base_ver,
      base_apk_sha256: $base_sha,
      base_source: $base_source,
      profile: $profile,
      cloud_gate_mode: (if $profile == "private-p9-eu-330212" then "p9-eu-330212" else "cloud-off" end),
      cloud_gate_comment: $comment,
      build_type: "release",
      abis: ["arm64-v8a", "armeabi-v7a", "x86_64"],
      certificate_sha256: $cert,
      pre_sign_apk_sha256: $pre_sign,
      payload_sha256: $payload,
      apk_sha256: $sha,
      apk_bytes: $bytes,
      ciphertext_sha256: $cipher,
      recipient_certificate_sha256: $recip,
      upgrade_api: 35,
      wifi_positions_enabled: true,
      shared_outing_enabled: $shared,
      downgrade_rejected: true,
      diagnostics_cloud_available: ($profile == "private-p9-eu-330212"),
      legacy_cloud_configured: false,
      upgrade_egress_denied: true
    }' | tee "$out_val/signed-${version}-receipt.json" > "signed-${version}-receipt.json"
}

cmd_deliver_sites() {
  local stage_dir="${RUNNER_TEMP:?}/convoy-lean-delivery"
  local req="$stage_dir/request.json"
  [[ -f "$req" ]] || die "Run gate-delivery before deliver-sites"

  local op version base_ver base_sha source profile owner_cert recip_cert payload comment
  op=$(jq -er '.operation' "$req")
  version=$(jq -er '.version_code' "$req")
  base_ver=$(jq -er '.base_version_code' "$req")
  base_sha=$(jq -er '.base_apk_sha256' "$req")
  source=$(jq -er '.source_sha' "$req")
  profile=$(jq -er '.profile' "$req")
  local mode
  mode=$(cloud_mode_for "$profile" "$version")
  [[ "$(jq -er '.cloud_mode' "$req")" == "$mode" ]] || die "Profile/cloud mode mismatch"
  owner_cert=$(jq -er '.expected_owner_cert_sha256' "$req")
  recip_cert=$(jq -er '.transport_recipient_sha256' "$req")
  payload=$(jq -er '.expected_payload_sha256' "$req")
  comment=$(jq -er '.owner_approval_comment' "$req")

  local work _cleanup
  work=$(mktemp -d "$RUNNER_TEMP/convoy-sites.XXXXXX")
  printf -v _cleanup 'rm -rf -- %q' "$work"
  trap "$_cleanup" EXIT
  load_and_verify_recipient_private_key "$work/recipient.pem" "$recip_cert"

  local apk receipt
  [[ "$op" == "deliver-sites" ]] || die "Separate validated delivery required"
  receipt="$stage_dir/validated/signed-${version}-receipt.json"
  apk="$work/Convoy-Outdoor-Beta-${version}.apk"
  openssl cms -decrypt -binary -inform DER \
    -in "$stage_dir/validated/Convoy-Outdoor-Beta-${version}.apk.cms" \
    -recip "$work/recipient.pem" -inkey "$work/recipient.pem" \
    -out "$apk"
  [[ -f "$receipt" && -f "$apk" ]] || die "Validated APK and receipt required before Sites delivery"

  local expected_hash expected_size
  expected_hash=$(jq -er \
    --arg mode "$mode" --arg source "$source" --arg profile "$profile" --argjson ver "$version" \
    --argjson bver "$base_ver" --arg bsha "$base_sha" --arg payload "$payload" \
    --arg cert "$owner_cert" --arg comment "$comment" '
    select(
      .schema == "convoy-lean-validated-receipt-v1" and
      .stage == "validated_distributable" and .distributable == true and .upgrade_verified == true and
      .source_sha == $source and .version_code == $ver and .base_version_code == $bver and
      .base_apk_sha256 == $bsha and .profile == $profile and
      .package == "com.example.convoy_mesh.outdoor" and .cloud_gate_mode == $mode and
      .cloud_gate_comment == $comment and .certificate_sha256 == $cert and
      .payload_sha256 == $payload and .upgrade_api == 35 and .downgrade_rejected == true and
      .shared_outing_enabled == ($profile != "private-ble-cloud-off") and
      .diagnostics_cloud_available == ($mode == "p9-eu-330212") and .legacy_cloud_configured == false and
      .upgrade_egress_denied == true
    ) | .apk_sha256 | strings | select(test("^[0-9a-f]{64}$"))
  ' "$receipt") || die "Refusing Sites promotion: receipt is not validated_distributable"
  expected_size=$(jq -er '.apk_bytes | numbers' "$receipt")
  printf '%s  %s\n' "$expected_hash" "$apk" | sha256sum --check - >/dev/null || die "Validated APK hash mismatch before Sites stage"
  test "$(stat -c%s "$apk")" = "$expected_size" || die "Validated APK byte size mismatch before Sites stage"
  verify_apk_identity_and_cert "$apk" "com.example.convoy_mesh.outdoor" "$version" "0.7.7-outdoor" "$owner_cert"

  refresh_sites_token() {
    local min_ttl=$1 budget=${CONVOY_SITES_LEASE_BUDGET:-180}
    local prev=${CURRENT_WRAPPED_LEASE:-}
    local next="$work/lease.next.json"
    local deadline=$((SECONDS + budget))
    while :; do
      if timeout 15 gh api -H 'Accept: application/vnd.github.raw+json' \
          "repos/$EXPECTED_REPO/contents/.github/convoy-beta-sites-lease.json?ref=$EXPECTED_BRANCH" \
          > "$next" 2>/dev/null &&
        jq -e --arg run "${GITHUB_RUN_ID:?}" --arg attempt "${GITHUB_RUN_ATTEMPT:?}" \
          --arg source "$source" --argjson version "$version" --argjson min_ttl "$min_ttl" '
          .run == $run and .attempt == $attempt and .source_sha == $source and .version_code == $version and
          (.wrapped_token | type == "string" and length > 0) and
          (.expires_at | type == "number") and .expires_at > (now + $min_ttl)
        ' "$next" >/dev/null 2>&1 &&
        [[ "$(jq -r '.wrapped_token' "$next")" != "$prev" ]] &&
        jq -er '.wrapped_token' "$next" | base64 --decode |
          openssl pkeyutl -decrypt -inkey "$work/recipient.pem" -pkeyopt rsa_padding_mode:oaep \
            -pkeyopt rsa_oaep_md:sha256 > "$work/token.next" 2>/dev/null; then
        local tok
        tok=$(cat "$work/token.next")
        if [[ "$tok" =~ ^[a-zA-Z0-9_-]+$ ]]; then
          printf '%s\n' "$tok" > "$work/token"
          CURRENT_WRAPPED_LEASE=$(jq -r '.wrapped_token' "$next")
          cp -- "$next" "$work/lease.json"
          rm -f -- "$work/token.next"
          return 0
        fi
      fi
      (( SECONDS + 5 < deadline )) || break
      sleep 5
    done
    die "Sites transport credential unavailable or expired before deadline"
  }

  sites_git() {
    if [[ ! -f "$work/lease.json" ]] || ! jq -e '.expires_at > (now + 60)' "$work/lease.json" >/dev/null 2>&1; then
      refresh_sites_token 120
    fi
    local tok
    read -r tok < "$work/token"
    if ! GIT_TERMINAL_PROMPT=0 GIT_CONFIG_COUNT=2 \
        GIT_CONFIG_KEY_0="http.$SITE_REMOTE.extraHeader" \
        GIT_CONFIG_VALUE_0="Authorization: Bearer $tok" \
        GIT_CONFIG_KEY_1="http.postBuffer" \
        GIT_CONFIG_VALUE_1="67108864" \
        git "$@"; then
      refresh_sites_token 120
      read -r tok < "$work/token"
      GIT_TERMINAL_PROMPT=0 GIT_CONFIG_COUNT=2 \
        GIT_CONFIG_KEY_0="http.$SITE_REMOTE.extraHeader" \
        GIT_CONFIG_VALUE_0="Authorization: Bearer $tok" \
        GIT_CONFIG_KEY_1="http.postBuffer" \
        GIT_CONFIG_VALUE_1="67108864" \
        git "$@"
    fi
  }

  refresh_sites_token 150
  sites_git clone --quiet --depth 1 --branch main "$SITE_REMOTE" "$work/site"
  (
    cd "$work/site"
    jq -e --arg id "$SITE_ID" '.project_id == $id and .static.directory == "dist"' .openai/hosting.json >/dev/null ||
      die "Unexpected Sites hosting.json project_id"
    if cmp -s "$receipt" dist/receipt.json; then
      python3 "$SCRIPT_DIR/convoy_site_readback.py" "$receipt" --source dist
      printf 'SOURCE_PREPARED %s (already promoted, HTTP verification pending)\n' "$(git rev-parse HEAD)"
      exit 0
    fi
    jq -e --arg sha "$base_sha" --argjson bver "$base_ver" --arg cert "$owner_cert" '
      .apk_sha256 == $sha and .version_code == $bver and
      .package == "com.example.convoy_mesh.outdoor" and .certificate_sha256 == $cert
    ' dist/receipt.json >/dev/null || die "Private Git receipt does not match expected baseline +$base_ver ($base_sha)"

    local base_parts_dir
    base_parts_dir=$(sed -n "s/.*fetch('\(beta${base_ver}-[^/]*\)\/part-'.*/dist\/\1/p" dist/download.js | head -n 1)
    [[ -n "$base_parts_dir" && -d "$base_parts_dir" ]] ||
      die "Cannot locate Git baseline parts directory for +$base_ver in dist/"
    test "$(cat "$base_parts_dir"/part-* | sha256sum | awk '{print $1}')" = "$base_sha" ||
      die "Private Git baseline parts do not reconstruct expected SHA-256"

    local parts_dir="dist/beta${version}-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}"
    mkdir -p "$parts_dir"
    split -b 8388608 -d -a 2 "$apk" "$parts_dir/part-"
    test "$(cat "$parts_dir"/part-* | sha256sum | awk '{print $1}')" = "$expected_hash"

    git config user.name 'Convoy protected CI'
    git config user.email 'actions@users.noreply.github.com'
    local parts=("$parts_dir"/part-*)
    local idx
    for ((idx=0; idx<${#parts[@]}; idx+=4)); do
      git add "${parts[@]:idx:4}"
      if git diff --cached --quiet; then continue; fi
      git commit --quiet -m "Stage verified private Outdoor +${version} APK parts"
      sites_git push --quiet origin HEAD:refs/heads/main
    done

    sites_git fetch --quiet origin refs/heads/main
    test "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)"
    test "$(for part in "${parts[@]}"; do git show "FETCH_HEAD:$part"; done | sha256sum | awk '{print $1}')" = "$expected_hash" ||
      die "Remote staged parts verification failed; aborting before HTML/receipt promotion"

    python3 - "$expected_hash" "$expected_size" "$parts_dir" "$base_sha" "$version" "$base_ver" <<'PY'
import hashlib, json, re, sys
from pathlib import Path

digest, size, directory, base_hash, version, base = sys.argv[1:]
page = Path("dist/index.html")
old_apk = f"Convoy-Outdoor-Beta-{base}.apk"
new_apk = f"Convoy-Outdoor-Beta-{version}.apk"
page_text = page.read_text()
assert base_hash in page_text, "Expected baseline hash missing from dist/index.html"

rollback = Path(f"dist/beta{base}")
rollback.mkdir(exist_ok=False)
(rollback / "index.html").write_text(
    page_text.replace('"/download/', f'"/beta{base}/download/')
)
old_script = Path("dist/download.js").read_text()
(rollback / "download.js").write_text(
    old_script.replace("fetch('beta", "fetch('/beta")
    .replace("'/apk-download-worker.js", f"'/beta{base}/apk-download-worker.js")
    .replace('"/download/', f'"/beta{base}/download/')
)
worker = Path("dist/apk-download-worker.js")
if worker.is_file():
    (rollback / "apk-download-worker.js").write_text(
        worker.read_text().replace("'/download/'", f"'/beta{base}/download/'")
    )
(rollback / "receipt.json").write_bytes(Path("dist/receipt.json").read_bytes())

# Strip any previous rollback reference link before token substitution so historical +N links never duplicate or corrupt.
page_clean = re.sub(
    r'\s*<p><a href="/beta\d+/index\.html">Versione di riferimento \+\d+</a></p>',
    "",
    page_text,
)
prev_base = str(int(base) - 1)
token_dalla = "__CONVOY_DALLA_TOKEN__"
page_clean = page_clean.replace(f"dalla +{prev_base}", token_dalla)
page_clean = page_clean.replace(base_hash, digest)
page_clean = page_clean.replace(old_apk, new_apk)
page_clean = page_clean.replace(f"+{base}", f"+{version}")
page_clean = page_clean.replace(token_dalla, f"dalla +{base}")
page_clean = page_clean.replace(
    "</main>",
    f'<p><a href="/beta{base}/index.html">Versione di riferimento +{base}</a></p>\n</main>',
)
page_clean = re.sub(
    r"\d+,\d+ MB",
    f"{int(size) / 1_000_000:.1f} MB".replace(".", ","),
    page_clean,
)
page.write_text(
    re.sub(r'src="download\.js(?:\?v=[^"]+)?"', f'src="download.js?v={version}"', page_clean)
)

script = Path("dist/download.js")
text = script.read_text().replace(old_apk, new_apk)
text = re.sub(r"const expectedSize = \d+;", f"const expectedSize = {size};", text)
text = re.sub(r"const expectedDigest = '[a-f0-9]{64}';", f"const expectedDigest = '{digest}';", text)
text = re.sub(r"fetch\('[^']*/part-'", f"fetch('{directory.removeprefix('dist/')}/part-'", text)
assert all(v in text for v in (size, digest, directory.removeprefix("dist/"), new_apk))

if worker.is_file():
    manifest = []
    for part in sorted(Path(directory).glob("part-*")):
        with part.open("rb") as src:
            sha = hashlib.file_digest(src, "sha256").hexdigest()
        manifest.append({"path": part.relative_to("dist").as_posix(), "size": part.stat().st_size, "sha": sha})
    assert sum(item["size"] for item in manifest) == int(size)
    worker_text, replaced = re.subn(
        r"\Aconst parts = .*?;\n(?=const filename )",
        lambda _: "const parts = " + json.dumps(manifest, indent=2) + ";\n",
        worker.read_text(),
        flags=re.DOTALL,
    )
    assert replaced == 1 and old_apk in worker_text
    worker.write_text(worker_text.replace(old_apk, new_apk))
    worker_url = f"'/apk-download-worker.js?v={version}'"
    text = re.sub(r"'/apk-download-worker\.js(?:\?v=\d+)?'", worker_url, text)
    if "navigator.serviceWorker.controller &&" in text:
        text = text.replace(
            "navigator.serviceWorker.controller &&",
            f"navigator.serviceWorker.controller?.scriptURL === new URL({worker_url}, location.href).href &&",
        )
script.write_text(text)
PY

    cp -- "$receipt" dist/receipt.json
    git add dist/index.html dist/download.js dist/receipt.json "dist/beta${base_ver}"
    if [[ -f dist/apk-download-worker.js ]]; then git add dist/apk-download-worker.js; fi
    git commit --quiet -m "Prepare owner-private signed Outdoor +${version} download"
    sites_git push --quiet origin HEAD:refs/heads/main ||
      die "Promotion push not confirmed; reconcile private main before retrying deliver-sites"
    sites_git fetch --quiet origin refs/heads/main ||
      die "Promotion acknowledged but private readback pending; do not report delivery yet"

    test "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)"
    test "$(for part in "${parts[@]}"; do git show "FETCH_HEAD:$part"; done | sha256sum | awk '{print $1}')" = "$expected_hash"
    test "$(git show FETCH_HEAD:dist/receipt.json | sha256sum | awk '{print $1}')" = "$(sha256sum "$receipt" | awk '{print $1}')"
    test "$(git show "FETCH_HEAD:dist/beta${base_ver}/receipt.json" | jq -er '.apk_sha256')" = "$base_sha"
    test "$(git ls-tree -r --name-only FETCH_HEAD -- "$base_parts_dir" | LC_ALL=C sort |
      while read -r bpart; do git show "FETCH_HEAD:$bpart"; done | sha256sum | awk '{print $1}')" = "$base_sha"
    python3 "$SCRIPT_DIR/convoy_site_readback.py" "$receipt" --source dist
    printf 'SOURCE_PREPARED %s (+%s staged, +%s rollback preserved, HTTP verification pending)\n' \
      "$(git rev-parse HEAD)" "$version" "$base_ver"
  )
  rm -f -- "$work/recipient.pem" "$work/token"
  unset WIFI23_RECIPIENT_PEM
}

case "${1:-}" in
  dev-check) shift; cmd_dev_check "$@" ;;
  prepare-candidate) shift; cmd_prepare_candidate "$@" ;;
  preflight-candidate) shift; cmd_preflight_candidate "$@" ;;
  seal-candidate) shift; cmd_seal_candidate "$@" ;;
  print-approval) shift; cmd_print_approval "$@" ;;
  seal-baseline) shift; cmd_seal_baseline "$@" ;;
  prepare-delivery) shift; cmd_prepare_delivery "$@" ;;
  gate-delivery) shift; cmd_gate_delivery "${1:-}" ;;
  stage-transport) cmd_gate_delivery "$REPO_ROOT/.github/convoy-beta-transport-request.json" transport ;;
  await-transport) cmd_await_transport ;;
  sign-candidate) shift; cmd_sign_candidate "$@" ;;
  prepare-upgrade-inputs) shift; cmd_prepare_upgrade_inputs "$@" ;;
  finalize-validated) shift; cmd_finalize_validated "$@" ;;
  deliver-sites) shift; cmd_deliver_sites "$@" ;;
  *)
    cat >&2 <<'USAGE'
Usage: convoy_lean_delivery.sh <command> [args...]
Owner deterministic commands (no AI credits required):
  dev-check [--test <dart_test>] [--analyze] [--kotlin] [--debug-apk]
  prepare-candidate --version <N> --source <40-hex> --profile private-p9-cloud-off|private-ble-cloud-off|private-p9-eu-330212
  print-approval <candidate-receipt.json>
  seal-baseline --apk <Convoy-Outdoor-Beta-base.apk> --version <base> --out-dir <dir>
  prepare-delivery --operation <sign-and-upgrade|sign-only|upgrade-only|deliver-sites> --comment <id> ...

Runner pipeline commands:
  preflight-candidate [request.json]
  seal-candidate <request.json> <app-release.apk> <out_dir>
  gate-delivery [request.json]
  sign-candidate [preupgrade_out_dir]
  prepare-upgrade-inputs
  finalize-validated <validated_out_dir>
  deliver-sites
USAGE
    exit 2
    ;;
esac
