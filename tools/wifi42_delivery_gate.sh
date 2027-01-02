#!/usr/bin/env bash
set -euo pipefail

# This gate is invoked only by the protected +42 workflow after environment approval.
# It binds all valid source/compile/unit/MethodChannel checks to the original CI run
# (preserving its exact single-step Outdoor ADB failure without rewriting history)
# and binds the complementary API 35 Outdoor Release smoke to the isolated recovery run,
# verifying exact source SHA, profile, non-expired artifacts, receipt and payload hash.
repo=Arduino89/convoy-mesh
branch=experiment/wifi-direct-offline-lab-20261121
source=3912b6781467cc5b0ead907c8cab5064f0428fa4
run=48713085293
job=149740935077
attempt=1
provenance_artifact_id=16487750067
failure_artifact_id=16487605887
recovery_workflow_sha=3bda0740ec49bd5937cf7bb9cf27c8bff367470c
recovery_run=48721537522
recovery_job=149768868212
recovery_attempt=1
recovery_artifact_id=16491935016
recovery_apk_sha256=f433b697cea6e45778f2a10067040a170e3a8cf574743a213f280e24429ed6ff
expected_payload_sha256=36303269f7d5d0538c415c7490c2c3216b5e4cfabfe31064c0ac621a81e20c5c
profile=private-42
package=com.example.convoy_mesh.outdoor
mode=cloud-off-42
request=.github/convoy-wifi42-signing-request.json
approval="CM42-P9-PRIVATE-APK APPROVO +42 CLOUD OFF $source"

test "${GITHUB_REPOSITORY:?}" = "$repo"
test "${GITHUB_REF_NAME:?}" = "$branch"

comment=$(jq -er \
  --arg source "$source" \
  --arg run "$run" \
  --argjson attempt "$attempt" \
  --arg rec_run "$recovery_run" \
  --argjson rec_attempt "$recovery_attempt" \
  --arg rec_wf "$recovery_workflow_sha" \
  --arg payload "$expected_payload_sha256" \
  --arg mode "$mode" '
  select(
    .source_sha == $source and
    .run == $run and
    .ci_attempt == $attempt and
    .outdoor_recovery_run == $rec_run and
    .outdoor_recovery_attempt == $rec_attempt and
    .outdoor_recovery_workflow_sha == $rec_wf and
    .expected_payload_sha256 == $payload and
    .owner_authorized == true and
    .cloud_mode == $mode
  ) |
  .cloud_gate_comment | strings | select(test("^[1-9][0-9]*$"))' "$request")

gh api "repos/$repo/issues/comments/$comment" |
  jq -e --arg issue "https://api.github.com/repos/$repo/issues/10" --arg approval "$approval" '
    .issue_url == $issue and .user.login == "Arduino89" and
    has("performed_via_github_app") and .performed_via_github_app == null and
    (.body | gsub("\r"; "") | split("\n") | index($approval) != null)' >/dev/null

# 1. Original CI run: must preserve exact failure conclusion caused solely by the
#    replaced Outdoor ADB step while requiring every other valid step to succeed.
gh api "repos/$repo/actions/runs/$run" |
  jq -e --arg source "$source" --arg branch "$branch" --argjson run_id "$run" --argjson attempt "$attempt" '
    .id == $run_id and .run_attempt == $attempt and .head_sha == $source and .head_branch == $branch and
    .status == "completed" and .conclusion == "failure" and
    .path == ".github/workflows/android-debug.yml"' >/dev/null

gh api "repos/$repo/actions/runs/$run/attempts/$attempt/jobs" |
  jq -e --argjson job "$job" '
    (.jobs | length) == 2 and
    any(.jobs[]; .name == "android-emulator-smoke" and .status == "completed" and .conclusion == "skipped") and
    any(.jobs[];
      .id == $job and .name == "build" and .status == "completed" and .conclusion == "failure" and
      (([
        "Capture exact source",
        "Upload source snapshot",
        "Install dependencies",
        "Test",
        "Upload test evidence",
        "Analyze",
        "Upload analyze log",
        "Build Android candidate",
        "Test native Wi-Fi Direct session guards",
        "Verify APK identity, signature and compatibility",
        "Upload build provenance",
        "Prepare KVM for Wi-Fi LAB smoke",
        "Build isolated Android invite harness",
        "Exercise Android MethodChannel invite on API 35",
        "Preserve Wi-Fi LAB smoke failure evidence"
      ] - [.steps[] | select(.status == "completed" and .conclusion == "success") | .name]) | length == 0) and
      ([.steps[] | select(.status != "completed" or (.conclusion != "success" and .conclusion != "skipped")) | .name]
        == ["Exercise Wi-Fi LAB and Outdoor on API 35"]) and
      ([.steps[] | select(.name == "Exercise Wi-Fi LAB and Outdoor on API 35" and .status == "completed" and .conclusion == "failure")]
        | length == 1) and
      (([.steps[] | select(.conclusion == "skipped") | .name] - [
        "Counterproof against the uncorrected Outdoor checkpoint",
        "Counterproof for warm GPS preview promotion",
        "Closed beta synthetic cloud round-trip sender",
        "Upload synthetic cloud manifest",
        "Upload APK artifact",
        "Split the exact APK for bounded downloads",
        "Upload APK transport part 00",
        "Upload APK transport part 01",
        "Upload APK transport part 02",
        "Upload APK transport part 03",
        "Upload APK transport part 04",
        "Upload APK transport part 05",
        "Upload APK transport part 06",
        "Upload APK transport part 07"
      ]) | length == 0)
    )' >/dev/null

gh api "repos/$repo/actions/runs/$run/artifacts" |
  jq -e --argjson prov_id "$provenance_artifact_id" --argjson fail_id "$failure_artifact_id" '
    any(.artifacts[]; .id == $prov_id and .name == "convoy-build-provenance" and .expired == false and .size_in_bytes > 0) and
    any(.artifacts[]; .id == $fail_id and .name == "convoy-wifi-smoke-failure" and .expired == false and .size_in_bytes > 0)' >/dev/null

# 2. Complementary isolated Outdoor Release recovery run: must be completely green
#    with zero failed or skipped jobs/steps and matching non-expired evidence receipt.
gh api "repos/$repo/actions/runs/$recovery_run" |
  jq -e --arg wf_sha "$recovery_workflow_sha" --arg branch "$branch" \
    --argjson rec_id "$recovery_run" --argjson rec_attempt "$recovery_attempt" '
    .id == $rec_id and .run_attempt == $rec_attempt and .head_sha == $wf_sha and .head_branch == $branch and
    .status == "completed" and .conclusion == "success" and
    .path == ".github/workflows/wifi42-outdoor-recovery.yml"' >/dev/null

gh api "repos/$repo/actions/runs/$recovery_run/attempts/$recovery_attempt/jobs" |
  jq -e --argjson rec_job "$recovery_job" '
    (.jobs | length) == 1 and
    (.jobs[0] |
      .id == $rec_job and .name == "outdoor" and .status == "completed" and .conclusion == "success" and
      all(.steps[]; .status == "completed" and .conclusion == "success") and
      (([
        "Restore reviewed Gradle dependencies",
        "Restore reviewed Gradle wrapper",
        "Require both exact Gradle cache hits",
        "Build exact private-42 Release",
        "Verify Release identity and record input APK",
        "Exercise Wi-Fi LAB and Outdoor on API 35",
        "Record verified Outdoor APK",
        "Capture AVD and host diagnostics",
        "Upload smoke evidence only"
      ] - [.steps[] | .name]) | length == 0)
    )' >/dev/null

gh api "repos/$repo/actions/runs/$recovery_run/artifacts" |
  jq -e --argjson art_id "$recovery_artifact_id" '
    ([.artifacts[] | select(.name == "convoy-wifi42-outdoor-evidence")] | length == 1) and
    any(.artifacts[]; .id == $art_id and .name == "convoy-wifi42-outdoor-evidence" and .expired == false and .size_in_bytes > 0)' >/dev/null

work=$(mktemp -d "${RUNNER_TEMP:-/tmp}/convoy-wifi42-gate.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

gh run download "$run" --repo "$repo" --name convoy-build-provenance --dir "$work/ci-provenance"
test "$(tr -d '\r\n' < "$work/ci-provenance/checkout-sha.txt")" = "$source"
grep -Fxq 'Outdoor +42 private-profile Release smoke. P9 on, cloud off. The CI key differs from the permanent beta certificate.' \
  "$work/ci-provenance/install-policy.txt"
grep -Fq "package: name='$package' versionCode='42' versionName='0.7.7-outdoor'" "$work/ci-provenance/apk-badging.txt"
grep -Fxq "native-code: 'arm64-v8a' 'armeabi-v7a' 'x86_64'" "$work/ci-provenance/apk-badging.txt"
if grep -Fxq application-debuggable "$work/ci-provenance/apk-badging.txt"; then exit 1; fi

gh run download "$recovery_run" --repo "$repo" --name convoy-wifi42-outdoor-evidence --dir "$work/recovery-evidence"
jq -e \
  --arg source "$source" \
  --arg wf_sha "$recovery_workflow_sha" \
  --arg rec_run "$recovery_run" \
  --argjson rec_attempt "$recovery_attempt" \
  --arg profile "$profile" \
  --arg apk_sha "$recovery_apk_sha256" \
  --arg payload_sha "$expected_payload_sha256" '
  .source_sha == $source and
  .workflow_sha == $wf_sha and
  .run == $rec_run and
  .attempt == $rec_attempt and
  .profile == $profile and
  .api == 35 and
  .apk_sha256 == $apk_sha and
  .payload_sha256 == $payload_sha' "$work/recovery-evidence/outdoor-evidence/receipt.json" >/dev/null

test "$(cut -d' ' -f1 "$work/recovery-evidence/outdoor-evidence/apk.sha256")" = "$recovery_apk_sha256"
test "$(tr -d '\r\n' < "$work/recovery-evidence/outdoor-evidence/payload.sha256")" = "$expected_payload_sha256"
grep -Fq "package: name='$package' versionCode='42' versionName='0.7.7-outdoor'" \
  "$work/recovery-evidence/outdoor-evidence/badging.txt"
grep -Fxq "native-code: 'arm64-v8a' 'armeabi-v7a' 'x86_64'" \
  "$work/recovery-evidence/outdoor-evidence/badging.txt"
grep -Fxq "application-label:'Convoy Outdoor LAB'" \
  "$work/recovery-evidence/outdoor-evidence/badging.txt"
if grep -Fxq application-debuggable "$work/recovery-evidence/outdoor-evidence/badging.txt"; then exit 1; fi
grep -q '^PASS: exact APK/build stamp' "$work/recovery-evidence/emulator-artifacts/result.txt"
grep -Fxq 'PASS: P9 Release shows both Outdoor modes, starts shared only after explicit choice and stops its runtime.' \
  "$work/recovery-evidence/emulator-artifacts/shared-outing.txt"

{
  printf 'source=%s\n' "$source"
  printf 'ci_run=%s\n' "$run"
  printf 'ci_attempt=%s\n' "$attempt"
  printf 'ci_job=%s\n' "$job"
  printf 'outdoor_recovery_run=%s\n' "$recovery_run"
  printf 'outdoor_recovery_attempt=%s\n' "$recovery_attempt"
  printf 'outdoor_recovery_job=%s\n' "$recovery_job"
  printf 'outdoor_recovery_workflow_sha=%s\n' "$recovery_workflow_sha"
  printf 'outdoor_recovery_apk_sha256=%s\n' "$recovery_apk_sha256"
  printf 'expected_payload_sha256=%s\n' "$expected_payload_sha256"
  printf 'cloud_mode=%s\n' "$mode"
  printf 'cloud_comment=%s\n' "$comment"
} >> "${GITHUB_OUTPUT:?}"
