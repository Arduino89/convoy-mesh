#!/usr/bin/env bash
set -euo pipefail

# This gate is invoked only by the protected +42 workflow after environment approval.
repo=Arduino89/convoy-mesh
branch=experiment/wifi-direct-offline-lab-20261121
source=3912b6781467cc5b0ead907c8cab5064f0428fa4
run=48713085293
job=149740935077
attempt=1
mode=cloud-off-42
request=.github/convoy-wifi42-signing-request.json
approval="CM42-P9-PRIVATE-APK APPROVO +42 CLOUD OFF $source"

test "${GITHUB_REPOSITORY:?}" = "$repo"
test "${GITHUB_REF_NAME:?}" = "$branch"
comment=$(jq -er --arg source "$source" --arg run "$run" --argjson attempt "$attempt" --arg mode "$mode" '
  select(.source_sha == $source and .run == $run and .ci_attempt == $attempt and
    .owner_authorized == true and .cloud_mode == $mode) |
  .cloud_gate_comment | strings | select(test("^[1-9][0-9]*$"))' "$request")
gh api "repos/$repo/issues/comments/$comment" |
  jq -e --arg issue "https://api.github.com/repos/$repo/issues/10" --arg approval "$approval" '
    .issue_url == $issue and .user.login == "Arduino89" and
    has("performed_via_github_app") and .performed_via_github_app == null and
    (.body | gsub("\r"; "") | split("\n") | index($approval) != null)' >/dev/null

gh api "repos/$repo/actions/runs/$run" |
  jq -e --arg source "$source" --arg branch "$branch" --argjson attempt "$attempt" '
    .run_attempt == $attempt and .head_sha == $source and .head_branch == $branch and
    .conclusion == "success" and .path == ".github/workflows/android-debug.yml"' >/dev/null

gh api "repos/$repo/actions/runs/$run/attempts/$attempt/jobs" |
  jq -e --argjson job "$job" '
    any(.jobs[]; .id == $job and .name == "build" and .conclusion == "success" and
      ((["Test", "Analyze", "Build Android candidate", "Test native Wi-Fi Direct session guards",
         "Verify APK identity, signature and compatibility", "Exercise Wi-Fi LAB and Outdoor on API 35",
         "Exercise Android MethodChannel invite on API 35"] -
        [.steps[] | select(.status == "completed" and .conclusion == "success") | .name]) | length == 0))' >/dev/null

printf 'source=%s\nci_run=%s\nci_attempt=%s\nci_job=%s\ncloud_mode=%s\ncloud_comment=%s\n' \
  "$source" "$run" "$attempt" "$job" "$mode" "$comment" >> "${GITHUB_OUTPUT:?}"
