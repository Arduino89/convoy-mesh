"""Offline ReactiveCircus v2 boundary test. Run from repository root."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import tempfile

import yaml

steps = {}
for path in Path(".github/workflows").glob("convoy-beta-*.yml"):
    for job in yaml.safe_load(path.read_text())["jobs"].values():
        for step in job["steps"]:
            if "id" in step:
                steps[step["id"]] = step

values = dict(cloud_off="true", shared_outing="true", version_code="43", base_version_code="42", source_sha="a"*40)


def render(script):
    return re.sub(r"\$\{\{ steps\.\w+\.outputs\.(\w+) }}", lambda m: values[m[1]], script)


def check(name, kind, scenario, expected):
    step = steps[name]
    # v2 parseScript splits BEFORE sh -c. Never rely on local sh rejecting pipefail.
    lines = [s.strip() for s in render(step["with"]["script"]).splitlines()
             if s.strip() and not s.strip().startswith("#")]
    assert len(lines) == 1 and re.match(r'^(?:\w+="[^"]*" )*bash tools/convoy_', lines[0]), lines
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        stage = root / "convoy-lean-delivery"
        stage.mkdir()
        version = values["version_code"]
        (stage / f"Convoy-Outdoor-Beta-{values['base_version_code']}.apk").touch()
        apk = stage / f"Convoy-Outdoor-Beta-{version}.apk"
        apk.write_bytes(b"fixture")
        digest = hashlib.sha256(apk.read_bytes()).hexdigest()
        for f in (stage / f"signed-{version}.sha256", root / "candidate-pre-smoke.sha256"):
            f.write_text(f"{digest}  {apk}\n")
        if scenario == "integrity":
            apk.write_bytes(b"changed")
        tools = root / "tools"
        tools.mkdir()
        for f in Path("tools").glob("convoy_*smoke*.sh"):
            (tools / f.name).symlink_to(f.resolve())
        (root / "candidate-source").mkdir()
        (root / "candidate-source/tools").symlink_to(tools)
        (tools / "wifi_direct_invite_smoke").mkdir()
        for f in ("android_require_root.sh", "wifi39_api35_probe.sh"):
            (tools / f).write_text("exit 0\n")
        for f in ("android_smoke.sh", "wifi_direct_invite_smoke/check.sh", "android_wifi23_signed_upgrade.sh"):
            check_mode = 'test "$EXPECTED_CLOUD_OFF" = "$MODE" || exit 99\n' if f == "android_wifi23_signed_upgrade.sh" else ""
            (tools / f).write_text(check_mode + 'touch ran\nexit "$CODE"\n')
        adb = root / "adb"
        adb.write_text("""#!/bin/sh
if [ "$2" = getprop ]; then
  if [ ! -f ran ] && [ "$CASE" != integrity ]; then echo 1; exit 0; fi
  case "$CASE" in
    offline|syntax|integrity) echo 'adb: device offline' >&2; exit 1 ;;
    unknown) exit 1 ;;
  esac
  echo 1
fi
""")
        adb.chmod(0o755)
        env = dict(os.environ, PATH=tmp+":"+os.environ["PATH"], RUNNER_TEMP=tmp,
                   CASE=scenario, CODE=str(expected), MODE=values["cloud_off"])

        def run(shell, command):
            return subprocess.run([shell, "-c", command], cwd=root, env=env,
                                  capture_output=True, text=True)

        classify = render(steps["classify_"+kind]["run"])
        assert run("bash", classify).returncode != 0  # no started marker
        result = run("sh", lines[0])
        assert result.returncode == expected, (name, scenario, result.stderr)
        assert (root / "ran").exists() == (scenario != "integrity")
        assert (run("bash", classify).returncode == 0) == (scenario == "offline"), (name, scenario)


for name, kind in (("outdoor_smoke", "outdoor"), ("invite_smoke", "invite"), ("signed_upgrade", "upgrade")):
    retry = "retry_"+name
    assert steps[retry]["with"] == steps[name]["with"]
    assert steps[retry]["if"] == f"steps.classify_{kind}.outcome == 'success'"
    for step in (name, retry):
        check(step, kind, "ok", 0)
        check(step, kind, "assertion", 5)
    for case, code in (("syntax", 2), ("offline", 1), ("unknown", 1)):
        check(name, kind, case, code)
    if kind != "invite":
        check(name, kind, "integrity", 1)
    print("PASS", name, retry)

values.update(cloud_off="false", version_code="44", base_version_code="43")
for step in ("signed_upgrade", "retry_signed_upgrade"):
    check(step, "upgrade", "ok", 0)
print("PASS EU +43 to +44 profile forwarded to upgrade and retry")
