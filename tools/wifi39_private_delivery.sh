#!/usr/bin/env bash
# Verify the signed baseline and stage its successor on the existing private Site.
# Only a wrapped, short-lived transport credential may use the public repo.
set -euo pipefail
set +x
umask 077
site_id=appgprj_6b0475c8e9348191bd3b3a0715880f9c
remote=https://git.chatgpt-team.site/58a70ba3-41f5-47ae-afae-59a6e052ab91/$site_id.git
version=${OUTDOOR_DELIVERY_VERSION:-39}
case "$version" in
  39)
    base_version=38 base_bytes=165512870 base_run=47340266834 base_attempt=1
    base_source=c196f999fccd5e4f49fa4edab71505a5aad0b064 ci_run=47512065438
    ;;
  40)
    base_version=39 base_bytes=165586598 base_run=47645640982 base_attempt=2
    base_source=3f11e72c23f607e52ee0c824463af0d07634bd19 ci_run=47680868857
    ;;
  41)
    base_version=40 base_bytes=59650129 base_run=47694099505 base_attempt=1
    base_source=66e4965dd26b994498bc25b988604c34b44230ff ci_run=47867389880
    test "${BASE_HASH:?}" = caf3fcb62e20aa793115a0c1bca6ed85d3bd740801d9a584a85c5450b1bbe6e0
    test "${CLOUD_MODE:?}" = pending-owner-exception-41
    [[ "${CLOUD_COMMENT:?}" =~ ^[1-9][0-9]*$ ]]
    ;;
  42)
    base_version=41 base_bytes=59842984 base_run=47943909107 base_attempt=1
    base_source=08c81c23f2accd226269d15f80c63e4ff5873d08 ci_run=${CI_RUN:?}
    [[ "$ci_run" =~ ^[1-9][0-9]*$ && "${CI_ATTEMPT:?}" =~ ^[1-9][0-9]*$ ]]
    test "${BASE_HASH:?}" = 58c3f9940d2f56a3156b71bfc8500e626e3819044f54efdd52d14a7cb0b05c54
    test "${CLOUD_MODE:?}" = cloud-off-42
    [[ "${CLOUD_COMMENT:?}" =~ ^[1-9][0-9]*$ ]]
    ;;
  *) exit 2 ;;
esac
private="${RUNNER_TEMP:?}/convoy-wifi$version-private"
: "${SOURCE_COMMIT:?}" "${BASE_HASH:?}"

git_settings() {
  local token
  read -r token < "$private/token" || return 1
  [[ "$token" =~ ^[a-zA-Z0-9_-]+$ ]] || return 1
  export GIT_CONFIG_COUNT=2 GIT_TERMINAL_PROMPT=0
  export GIT_CONFIG_KEY_0="http.$remote.extraHeader" GIT_CONFIG_VALUE_0="Authorization: Bearer $token"
  export GIT_CONFIG_KEY_1=http.postBuffer GIT_CONFIG_VALUE_1=67108864
}

transport_valid() {
  jq -e --arg run "$GITHUB_RUN_ID" --arg attempt "$GITHUB_RUN_ATTEMPT" \
    --arg source "$SOURCE_COMMIT" --argjson min_ttl "$min_ttl" \
    '.run == $run and .attempt == $attempt and .source_sha == $source and
      (.wrapped_token | type == "string" and length > 0) and
      (.expires_at | type == "number") and .expires_at > (now + $min_ttl)' "$1" >/dev/null 2>&1
}

refresh_transport() (
  local_key="$private/recipient.pem"
  next="$private/transport.next.json"
  : "${WIFI23_RECIPIENT_PEM:?Protected recipient key required for Sites access}"
  trap 'rm -f -- "$local_key" "$next" "$private/token.next"' EXIT
  printf '%s\n' "$WIFI23_RECIPIENT_PEM" > "$local_key" || exit 1
  unset WIFI23_RECIPIENT_PEM
  expected=7f4441ae6dea4a2821c8b03d41ddcdad8bf19d7b543352155048fab39bb95921
  test "$(openssl x509 -in "$local_key" -outform DER | sha256sum | cut -d' ' -f1)" = "$expected" || exit 1
  previous=$(jq -r '.wrapped_token // ""' "$private/transport.json" 2>/dev/null || true)
  echo 'Waiting for a fresh short-lived private Sites transport credential'
  deadline=$((SECONDS + renewal_budget))
  while :; do
    if timeout 15 gh api -H 'Accept: application/vnd.github.raw+json' \
        "repos/$GITHUB_REPOSITORY/contents/.github/convoy-wifi${version}-delivery.json?ref=$GITHUB_REF_NAME" \
        > "$next" 2>/dev/null && transport_valid "$next" &&
        [[ "$(jq -r '.wrapped_token' "$next")" != "$previous" ]] &&
        jq -er '.wrapped_token' "$next" | base64 --decode |
          openssl pkeyutl -decrypt -inkey "$local_key" -pkeyopt rsa_padding_mode:oaep \
            -pkeyopt rsa_oaep_md:sha256 > "$private/token.next" 2>/dev/null; then
      token=$(cat "$private/token.next")
      if [[ "$token" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        printf '%s\n' "$token" > "$private/token" || exit 1
        mv -- "$next" "$private/transport.json" || exit 1
        exit 0
      fi
    fi
    (( SECONDS + 10 < deadline )) || break
    sleep 10
  done
  echo 'Fresh Sites credential unavailable before the runner deadline' >&2
  exit 1
)

stage_renew() {
  local started=$SECONDS result=0
  refresh_transport || result=$?
  renewal_budget=$((renewal_budget - (SECONDS - started)))
  return "$result"
}

authenticated_git() (
  git_settings || return 1
  exec env -u WIFI23_RECIPIENT_PEM git "$@"
)

sites_git() {
  if ! transport_valid "$private/transport.json"; then
    stage_renew || return 1
  fi
  if ! authenticated_git "$@"; then
    # Retrying the same Git operation is safe even if the server already
    # accepted it and only its response was lost.
    stage_renew || return 1
    authenticated_git "$@"
  fi
}

if [[ ${1:?operation required} == prepare ]]; then
  mkdir "$private"
  min_ttl=480 renewal_budget=600
  refresh_transport
  unset WIFI23_RECIPIENT_PEM
  git_settings
  git clone --quiet --depth 1 --branch main "$remote" "$private/site"
  cd "$private/site"
  jq -e --arg id "$site_id" '.project_id == $id and .static.directory == "dist"' .openai/hosting.json >/dev/null
  jq -e --arg sha "$BASE_HASH" --argjson version "$base_version" --argjson bytes "$base_bytes" \
    --arg source "$base_source" --arg run "$base_run" --arg attempt "$base_attempt" \
    '.apk_sha256 == $sha and .version_code == $version and
     .package == "com.example.convoy_mesh.outdoor" and .source_sha == $source and
     .certificate_sha256 == env.EXPECTED_CERT and .apk_bytes == $bytes and
     .signing_run == $run and .attempt == $attempt and .upgrade_api == 35' dist/receipt.json >/dev/null
  base_apk="$private/Convoy-Outdoor-Beta-$base_version.apk"
  cat "dist/beta$base_version-$base_run-$base_attempt"/part-* > "$base_apk"
  test "$(stat -c%s "$base_apk")" = "$base_bytes"
  printf '%s  %s\n' "$BASE_HASH" "$base_apk" | sha256sum --check -
  exit
fi

test "$1" = stage
# Keep the PEM as a shell variable for renewal, outside all child environments.
export -n WIFI23_RECIPIENT_PEM
min_ttl=150 renewal_budget=180
apk=$(realpath "${2:?verified APK required}")
receipt=$(realpath "${3:?verified receipt required}")
expected_hash=$(jq -er '.apk_sha256 | strings | select(test("^[0-9a-f]{64}$"))' "$receipt")
expected_size=$(jq -er '.apk_bytes | numbers' "$receipt")
printf '%s  %s\n' "$expected_hash" "$apk" | sha256sum --check -
test "$(stat -c%s "$apk")" = "$expected_size"
jq -e --arg source "$SOURCE_COMMIT" --arg run "$GITHUB_RUN_ID" --arg attempt "$GITHUB_RUN_ATTEMPT" \
  --argjson version "$version" --arg ci "$ci_run" \
  --arg mode "${CLOUD_MODE:-}" --arg comment "${CLOUD_COMMENT:-}" --argjson ci_attempt "${CI_ATTEMPT:-1}" \
  '.source_sha == $source and .signing_run == $run and .attempt == $attempt and .version_code == $version and .upgrade_api == 35 and .ci_run == $ci and .ci_attempt == $ci_attempt and
   ($version < 40 or (.build_type == "release" and .abis == ["arm64-v8a","armeabi-v7a","x86_64"])) and
   ($version < 41 or (.cloud_gate_mode == $mode and .cloud_gate_comment == $comment and .wifi_positions_enabled == true)) and
   .package == "com.example.convoy_mesh.outdoor" and .certificate_sha256 == env.EXPECTED_CERT and
   (.diagnostics_cloud_available == ($version < 42)) and .legacy_cloud_configured == false and .upgrade_egress_denied == true and
   ($version < 42 or (
     .shared_outing_enabled == true and .downgrade_rejected == true and
     .ci_conclusion == "failure" and .ci_failed_step == "Exercise Wi-Fi LAB and Outdoor on API 35" and
     .outdoor_recovery_run == env.OUTDOOR_RECOVERY_RUN and
     .outdoor_recovery_attempt == (env.OUTDOOR_RECOVERY_ATTEMPT | tonumber) and
     .outdoor_recovery_job == (env.OUTDOOR_RECOVERY_JOB | tonumber) and
     .outdoor_recovery_workflow_sha == env.OUTDOOR_RECOVERY_WORKFLOW_SHA and
     .payload_sha256 == env.EXPECTED_PAYLOAD_SHA256 and
     (.pre_sign_apk_sha256 | type == "string" and test("^[0-9a-f]{64}$") and . != env.EXPECTED_CERT)
   ))' "$receipt" >/dev/null
cd "$private/site"
parts_dir="dist/beta$version-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
mkdir -p "$parts_dir"
split -b 8388608 -d -a 2 "$apk" "$parts_dir/part-"
test "$(cat "$parts_dir"/part-* | sha256sum | cut -d' ' -f1)" = "$expected_hash"
git config user.name 'Convoy protected CI'
git config user.email 'actions@users.noreply.github.com'
parts=("$parts_dir"/part-*)
for ((index=0; index<${#parts[@]}; index+=4)); do
  git add "${parts[@]:index:4}"
  git commit --quiet -m 'Stage verified private APK parts'
  sites_git push --quiet origin HEAD:refs/heads/main
done
# Verify all remote parts while the page and receipt still reference the rollback version.
sites_git fetch --quiet origin refs/heads/main
test "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)"
test "$(for part in "${parts[@]}"; do git show "FETCH_HEAD:$part"; done | sha256sum | cut -d' ' -f1)" = "$expected_hash"
python3 - "$expected_hash" "$expected_size" "$parts_dir" "$BASE_HASH" "$version" "$base_version" <<'PY'
import hashlib
import json
from pathlib import Path
import re
import sys

digest, size, directory, base_hash, version, base = sys.argv[1:]
page = Path("dist/index.html")
old_apk = f"Convoy-Outdoor-Beta-{base}.apk"
new_apk = f"Convoy-Outdoor-Beta-{version}.apk"
page_text = page.read_text()
if version == "42":
    # Keep both the existing parts and a separate, authenticated download page.
    # A nested service-worker scope lets the +41 and +42 streams coexist.
    assert base_hash in page_text
    rollback = Path("dist/beta41")
    rollback.mkdir(exist_ok=False)
    (rollback / "index.html").write_text(
        page_text.replace('"/download/', '"/beta41/download/')
    )
    old_script = Path("dist/download.js").read_text()
    (rollback / "download.js").write_text(
        old_script.replace("fetch('beta", "fetch('/beta")
        .replace("/apk-download-worker.js", "/beta41/apk-download-worker.js")
        .replace('"/download/', '"/beta41/download/')
    )
    worker_text = Path("dist/apk-download-worker.js").read_text()
    (rollback / "apk-download-worker.js").write_text(
        worker_text.replace("'/download/'", "'/beta41/download/'")
    )
    (rollback / "receipt.json").write_bytes(Path("dist/receipt.json").read_bytes())
page_text = page_text.replace(base_hash, digest)
page_text = page_text.replace(f"+{base}", f"+{version}").replace(f"dalla +{int(base) - 1}", f"dalla +{base}").replace(old_apk, new_apk)
if version == "42":
    page_text = page_text.replace(
        '</main>', '<p><a href="/beta41/index.html">Versione di riferimento +41</a></p>\n</main>'
    )
page_text = re.sub(r"\d+,\d+ MB", f"{int(size) / 1_000_000:.1f} MB".replace(".", ","), page_text)
page.write_text(re.sub(r'src="download\.js(?:\?v=[^"]+)?"', f'src="download.js?v={version}"', page_text))
script = Path("dist/download.js")
text = script.read_text().replace(old_apk, new_apk)
text = re.sub(r"const expectedSize = \d+;", f"const expectedSize = {size};", text)
text = re.sub(r"const expectedDigest = '[a-f0-9]{64}';", f"const expectedDigest = '{digest}';", text)
text = re.sub(r"fetch\('[^']*/part-'", f"fetch('{directory.removeprefix('dist/')}/part-'", text)
assert all(value in text for value in (size, digest, directory.removeprefix("dist/"), new_apk))
worker = Path("dist/apk-download-worker.js")
if worker.is_file():
    manifest = []
    for part in sorted(Path(directory).glob("part-*")):
        with part.open("rb") as source:
            sha = hashlib.file_digest(source, "sha256").hexdigest()
        manifest.append({"path": part.relative_to("dist").as_posix(), "size": part.stat().st_size, "sha": sha})
    assert sum(part["size"] for part in manifest) == int(size)
    worker_text, replaced = re.subn(r"\Aconst parts = .*?;\n(?=const filename )",
                                    lambda _: "const parts = " + json.dumps(manifest, indent=2) + ";\n",
                                    worker.read_text(), flags=re.DOTALL)
    assert replaced == 1 and old_apk in worker_text
    worker.write_text(worker_text.replace(old_apk, new_apk))
    worker_url = f"'/apk-download-worker.js?v={version}'"
    text = re.sub(r"'/apk-download-worker\.js(?:\?v=\d+)?'", worker_url, text)
    text = text.replace("navigator.serviceWorker.controller &&",
                        f"navigator.serviceWorker.controller?.scriptURL === new URL({worker_url}, location.href).href &&")
script.write_text(text)
PY
cp "$receipt" dist/receipt.json
git add dist/index.html dist/download.js dist/receipt.json
if [[ "$version" == 42 ]]; then git add dist/beta41; fi
if [[ -f dist/apk-download-worker.js ]]; then git add dist/apk-download-worker.js; fi
git commit --quiet -m "Prepare owner-private signed Outdoor +$version download"
if ! sites_git push --quiet origin HEAD:refs/heads/main; then
  echo 'Promotion not confirmed. Reconcile private main before retrying delivery.' >&2
  exit 1
fi
# The final commit changes the page, manifest and receipt together.
if ! sites_git fetch --quiet origin refs/heads/main; then
  echo 'Promotion acknowledged. Private readback pending; do not report delivery yet.' >&2
  exit 1
fi
test "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)"
test "$(for part in "${parts[@]}"; do git show "FETCH_HEAD:$part"; done | sha256sum | cut -d' ' -f1)" = "$expected_hash"
test "$(git show FETCH_HEAD:dist/receipt.json | sha256sum | cut -d' ' -f1)" = "$(sha256sum "$receipt" | cut -d' ' -f1)"
if [[ "$version" == 42 ]]; then
  test "$(git show FETCH_HEAD:dist/beta41/receipt.json | jq -er .apk_sha256)" = "$BASE_HASH"
  base_parts="dist/beta$base_version-$base_run-$base_attempt"
  test "$(git ls-tree -r --name-only FETCH_HEAD -- "$base_parts" |
    while read -r part; do git show "FETCH_HEAD:$part"; done | sha256sum | cut -d' ' -f1)" = "$BASE_HASH"
fi
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GIT_CONFIG_KEY_1 GIT_CONFIG_VALUE_1
printf 'Private Site source prepared at %s\n' "$(git rev-parse HEAD)"
