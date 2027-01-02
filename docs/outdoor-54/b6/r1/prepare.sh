#!/usr/bin/env bash
# Run only inside the disposable +54 checkout. Copy field50, leave the checkout alone.
set -euo pipefail
umask 077
A=ConvoyMeshApp
R=experiments/wifi_direct_offline_lab/field50
mkdir -p "$A/build"
tmp=$(mktemp -d "$PWD/$A/build/r1.XXXXXXXX")
cp -R "$R" "$tmp/bank"
cd "$tmp/bank"
python3 - <<'PY'
from pathlib import Path
sql = Path("Sqlite.kt.in")
src = sql.read_text()
needle = "        db.read(sql, args).single().single().toLong()"
assert src.count(needle) == 1
# Throw once at the exact count read. The marker is external to SQLite.
sql.write_text(src.replace(needle, '''        run {
            if (sql == "SELECT count(*) FROM outings" && args == null) {
                val root = File(checkNotNull(System.getenv("BANK_STATE")))
                val armed = File(root, "read-armed")
                if (armed.exists()) {
                    check(armed.renameTo(File(root, "read-fired")))
                    throw java.io.IOException()
                }
            }
''' + "    " + needle + "\n        }"))
bank = Path("bank.dart")
src = bank.read_text()
assert src.count("Phone(this.jvm, this.i) {") == src.count("      runtimePulse: () async {") == 1
bank.write_text("import 'package:convoy_mesh/services/beta_diagnostics.dart' show P9Diagnostics;\n"
    + src.replace("Phone(this.jvm, this.i) {", "Phone(this.jvm, this.i, {P9Diagnostics? diag}) {")
         .replace("      runtimePulse: () async {", "      diagnostics: diag,\n      runtimePulse: () async {"))
PY
cd - >/dev/null
dir=$(FIELD_SQL=1 bash "$tmp/bank/prepare.sh" "$PWD/$A" "$KIT")
# Give the analyzer a real test location for the test-only diagnostic recorder.
suite=$(mktemp -d "$PWD/$A/test/b6r1.XXXXXXXX")
cp "$tmp/bank"/{bank,field_test,upgrade,reentry,recovery}.dart "$suite/"
sed -n '/^class _LocationPlatform /,/^class _Harness /{ /^class _Harness /!p; }' "$A/test/location_service_contract_test.dart" >> "$suite/field_test.dart"
printf '%s\n' "$suite" >"$dir/suite"
echo "$dir"
