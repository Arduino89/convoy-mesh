#!/bin/bash
set -euo pipefail
set +x
umask 077
repo=Arduino89/convoy-mesh
source_sha=a400df001cfae2a4a1bc2269d92dc7b9bbfcd645
payload=ec60375f5b014b895bc8ec44669bece87ca22216b7cedc5f8bc00d32d27680c5
unsigned=c16f24f94d6f04a1571bbc854d3090ba98930f0bac49690164b4e47d8d69e97d
cms=1b263b09e339bc7e08041876024a94555fc3f8cff96bcd7bf631877a3cdace6a
archive=32c043c3430154a87b524dd1e03280add94e9dc9c8f1282ce4e15543de459953
req=.github/aware-lab2-sign.json
work=${RUNNER_TEMP:?}/aware2-sign
pin=$(jq -er '.certificate_sha256 | select(test("^[0-9a-f]{64}$"))' "$req")
[[ "$pin" != dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965 ]]
[[ "$pin" != d34bc72d580318457f292d446f0ed05d5b05fca2e1b20963a6e75d41c4236fc5 ]]
verify() { printf '%s  %s\n' "$1" "$2" | sha256sum --check --status; }
if [[ "$1" == gate ]]; then
    mkdir "$work"
    comment=$(jq -er '.comment | strings | select(test("^[0-9]+$"))' "$req")
    line="AWARE LAB2 APPROVO FIRMA EU 330212 $source_sha $payload $pin"
    gh api "repos/$repo/issues/comments/$comment" | jq -e --arg line "$line" '
      .issue_url=="https://api.github.com/repos/Arduino89/convoy-mesh/issues/10" and
      .user.login=="Arduino89" and has("performed_via_github_app") and
      .performed_via_github_app==null and (.body|gsub("\r";"")|split("\n")|index($line)!=null)' >/dev/null
    gh api "repos/$repo/actions/runs/49509371950" | jq -e '
      .head_sha=="f87e35c8c2023604e65d56a8331472089ba9ea4e" and .run_attempt==1 and
      .path==".github/workflows/convoy-aware-lab2.yml" and .conclusion=="success"' >/dev/null
    gh api "repos/$repo/actions/jobs/152419787238" | jq -e '
      .run_id==49509371950 and .conclusion=="success" and (.steps|length>=9) and all(.steps[];.conclusion=="success")' >/dev/null
    gh api "repos/$repo/actions/artifacts/16862977684" | jq -e --arg sha "sha256:$archive" '
      .workflow_run.id==49509371950 and .expired==false and .digest==$sha and .name=="aware-lab2-encrypted"' >/dev/null
    gh api "repos/$repo/actions/artifacts/16862977684/zip" >"$work/input.zip" 2>/dev/null
    verify "$archive" "$work/input.zip"
    [[ "$(unzip -Z1 "$work/input.zip")" == aware2.apk.cms ]]
    unzip -p "$work/input.zip" aware2.apk.cms >"$work/input.cms"
    verify "$cms" "$work/input.cms"
    exit 0
fi
[[ "$1" == sign ]]
: "${RECIPIENT:?Missing transport key}" "${LAB_STORE:?Missing LAB keystore}" "${LAB_PASSWORD:?Missing LAB password}"
trap 'rm -rf -- "$work"' EXIT
bt="$ANDROID_HOME/build-tools/35.0.0"
verify "$cms" "$work/input.cms"
printf '%s\n' "$RECIPIENT" >"$work/recipient.pem"
printf %s "$LAB_STORE" | base64 -d >"$work/lab.p12"
unset LAB_STORE RECIPIENT
openssl x509 -in "$work/recipient.pem" -out "$work/public.pem"
openssl x509 -in "$work/public.pem" -checkend 3600 -noout
[[ "$(openssl x509 -in "$work/public.pem" -outform DER | sha256sum | cut -d' ' -f1)" == 7f4441ae6dea4a2821c8b03d41ddcdad8bf19d7b543352155048fab39bb95921 ]]
openssl cms -decrypt -binary -inform DER -in "$work/input.cms" -recip "$work/public.pem" -inkey "$work/recipient.pem" -out "$work/input.apk"
rm "$work/recipient.pem"
verify "$unsigned" "$work/input.apk"
[[ $(stat -c%s "$work/input.apk") == 747335 ]]
python3 tools/apk_payload_sha256.py --verify-input "$work/input.apk" "$payload"
[[ $(keytool -exportcert -keystore "$work/lab.p12" -storepass:env LAB_PASSWORD -alias aware-lab | sha256sum | cut -d' ' -f1) == "$pin" ]]
identity() {
    "$bt/zipalign" -c -P 16 4 "$1"
    "$bt/aapt2" dump badging "$1" >"$work/info"
    grep -F "package: name='lab.convoy.aware' versionCode='2' versionName='2.0-lab'" "$work/info"
    ! grep -q '^application-debuggable' "$work/info" || exit 1
}
identity "$work/input.apk"
signed="$work/Convoy-Aware-LAB-2.apk"
"$bt/apksigner" sign --ks "$work/lab.p12" --ks-key-alias aware-lab --ks-pass env:LAB_PASSWORD --v4-signing-enabled false --out "$signed" "$work/input.apk"
unset LAB_PASSWORD
rm "$work/lab.p12"
identity "$signed"
python3 tools/apk_payload_sha256.py --verify-signed "$work/input.apk" "$signed" "$payload"
"$bt/apksigner" verify --verbose --print-certs "$signed" >"$work/cert"
grep -Fx "Number of signers: 1" "$work/cert"
grep -Fx "Signer #1 certificate SHA-256 digest: $pin" "$work/cert"
mkdir sealed
openssl cms -encrypt -binary -aes-256-gcm -outform DER -in "$signed" -out sealed/lab2.apk.cms "$work/public.pem"
jq -n --arg cert "$pin" --arg source "$source_sha" --arg payload "$payload" --arg run "$GITHUB_RUN_ID" \
    --arg apk "$(sha256sum "$signed"|cut -d' ' -f1)" --argjson bytes "$(stat -c%s "$signed")" \
    --arg cipher "$(sha256sum sealed/lab2.apk.cms|cut -d' ' -f1)" \
    '{package:"lab.convoy.aware",version_code:2,source_sha:$source,run:$run,certificate_sha256:$cert,
      apk_bytes:$bytes,apk_sha256:$apk,payload_sha256:$payload,ciphertext_sha256:$cipher}' | tee sealed/receipt.json
