#!/usr/bin/env bash
# Retrieve verified +38 and stage verified +39 on the existing private Site.
# Only a wrapped, short-lived transport credential may use the public repo.
set -euo pipefail
set +x
umask 077
site_id=appgprj_6b0475c8e9348191bd3b3a0715880f9c
remote=https://git.chatgpt-team.site/58a70ba3-41f5-47ae-afae-59a6e052ab91/$site_id.git
private="${RUNNER_TEMP:?}/convoy-wifi39-private"
: "${SOURCE_COMMIT:?}"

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
        "repos/$GITHUB_REPOSITORY/contents/.github/convoy-wifi39-delivery.json?ref=$GITHUB_REF_NAME" \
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
  jq -e --arg sha "$BASE_HASH" '.apk_sha256 == $sha and .version_code == 38 and
    .package == "com.example.convoy_mesh.outdoor" and
    .source_sha == "c196f999fccd5e4f49fa4edab71505a5aad0b064" and
    .certificate_sha256 == env.EXPECTED_CERT and .apk_bytes == 165512870 and
    .signing_run == "47340266834" and .attempt == "1" and .upgrade_api == 35' dist/receipt.json >/dev/null
  cat dist/beta38-47340266834-1/part-* > "$private/Convoy-Outdoor-Beta-38.apk"
  printf '%s  %s\n' "$BASE_HASH" "$private/Convoy-Outdoor-Beta-38.apk" | sha256sum --check -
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
  '.source_sha == $source and .signing_run == $run and .attempt == $attempt and .version_code == 39 and .upgrade_api == 35 and .ci_run == "47512065438" and .ci_attempt == 1 and
   .package == "com.example.convoy_mesh.outdoor" and .certificate_sha256 == env.EXPECTED_CERT and
   .diagnostics_cloud_available == true and .legacy_cloud_configured == false and .upgrade_egress_denied == true' "$receipt" >/dev/null
cd "$private/site"
parts_dir="dist/beta39-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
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
# Verify all remote parts while the old page and receipt still point to +38.
sites_git fetch --quiet origin refs/heads/main
test "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)"
test "$(for part in "${parts[@]}"; do git show "FETCH_HEAD:$part"; done | sha256sum | cut -d' ' -f1)" = "$expected_hash"
python3 - "$expected_hash" "$expected_size" "$parts_dir" <<'PY'
import hashlib
import json
from pathlib import Path
import re
import sys

digest, size, directory = sys.argv[1:]
page = Path("dist/index.html")
old_apk = "Convoy-Outdoor-Beta-38.apk"
new_apk = "Convoy-Outdoor-Beta-39.apk"
page_text = page.read_text().replace("3854afeed6ff495df00b3800f904828d4159769e45d4a76aec4000ce5b76c4e9", digest)
page_text = page_text.replace("+38", "+39").replace("dalla +37", "dalla +38").replace(old_apk, new_apk)
page_text = re.sub(r"\d+,\d+ MB", f"{int(size) / 1_000_000:.1f} MB".replace(".", ","), page_text)
page.write_text(re.sub(r'src="download\.js(?:\?v=[^"]+)?"', 'src="download.js?v=39"', page_text))
script = Path("dist/download.js")
text = script.read_text().replace(old_apk, new_apk)
text = re.sub(r"const expectedSize = \d+;", f"const expectedSize = {size};", text)
text = re.sub(r"const expectedDigest = '[a-f0-9]{64}';", f"const expectedDigest = '{digest}';", text)
text = re.sub(r"fetch\('[^']*/part-'", f"fetch('{directory.removeprefix('dist/')}/part-'", text)
assert all(value in text for value in (size, digest, directory.removeprefix("dist/"), "Beta-39.apk"))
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
    worker_url = "'/apk-download-worker.js?v=39'"
    text = re.sub(r"'/apk-download-worker\.js(?:\?v=\d+)?'", worker_url, text)
    text = text.replace("navigator.serviceWorker.controller &&",
                        f"navigator.serviceWorker.controller?.scriptURL === new URL({worker_url}, location.href).href &&")
script.write_text(text)
PY
cp "$receipt" dist/receipt.json
git add dist/index.html dist/download.js dist/receipt.json
if [[ -f dist/apk-download-worker.js ]]; then git add dist/apk-download-worker.js; fi
git commit --quiet -m 'Prepare owner-private signed Outdoor +39 download'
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
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GIT_CONFIG_KEY_1 GIT_CONFIG_VALUE_1
printf 'Private Site source prepared at %s\n' "$(git rev-parse HEAD)"
