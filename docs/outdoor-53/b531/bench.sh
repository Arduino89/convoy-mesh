#!/usr/bin/env bash
# From the technical tree, same offline kit and prerequisites as ../bench.sh.
# Optional BASE_CP is the cp file prepared from the unmodified a16269b app.
set -euo pipefail
d=docs/outdoor-53/b531
work=$(FIELD_SQL=1 bash experiments/wifi_direct_offline_lab/field50/prepare.sh "$PWD/ConvoyMeshApp" "${KIT:?}")
cp=$(cat "$work/cp")
javac -cp "$cp" -d "$work/check" "$d/LateProbe.java" docs/outdoor-53/RadioProbe.java
if [[ -n "${BASE_CP:-}" ]]; then
  mkdir "$work/before"
  if java -cp "$work/check:$(cat "$BASE_CP")" com.example.convoy_mesh.LateProbe "$work/before" >"$work/red" 2>&1; then
    echo "Expected F1 on baseline" >&2
    exit 1
  fi
  grep -q 'deadline masked an actual callback' "$work/red"
  test "$(grep -c 'sameRadio=true late=false silent=true' "$work/red")" = 6
fi
java -cp "$work/check:$cp" com.example.convoy_mesh.LateProbe "$work" | tee "$work/green"
if [[ -n "${BASE_CP:-}" ]]; then
  diff -u <(head -6 "$work/red" | sed 's/late=false/late=true/') <(head -6 "$work/green")
fi
java -cp "$work/check:$cp" com.example.convoy_mesh.RadioProbe
cd ConvoyMeshApp
export CONVOY_B531_ENVELOPES="$work"
flutter --no-version-check test --no-pub -r expanded --concurrency=2 \
  test/outdoor531_pipeline_test.dart test/outdoor53_diagnostics_test.dart \
  test/outdoor53_log_test.dart test/p9_diagnostics_test.dart \
  test/beta_diagnostic_http_test.dart test/wifi_direct_android_sequence_test.dart
flutter --no-version-check test --no-pub -r expanded test/shared_outing_controller_test.dart \
  --plain-name 'P9 traces a completed empty scan'
