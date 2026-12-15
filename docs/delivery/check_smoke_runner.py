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
            if f == "android_smoke.sh":
                (tools / f).write_text('test -n "$CANDIDATE_EGRESS_PROBE" || exit 99\ntouch ran\nexit "$CODE"\n')
                continue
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

# Exercise the real pre-launch boundary with a synthetic Android shell.
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    adb = root / "adb"
    adb.write_text("""#!/bin/bash
echo "$*" >> calls
case "$*" in
  install*) echo Success ;;
  "shell cmd package list"*) echo package:com.example.convoy_mesh.outdoor uid:10123 ;;
  "shell su 10123 id -u") echo 10123 ;;
  "shell su 10123 "*)
    if test -f denied; then
      if [[ "$FAIL" == leak && "$*" == *"::1"* ]]; then echo convoy-probe; exit 0; fi
      echo refused; exit 1
    fi
    echo convoy-probe ;;
  "shell /system/bin/toybox nc"*) echo convoy-probe ;;
  "shell ip6tables -w -C"*) test "$FAIL" != rule || exit 1; touch denied ;;
  "shell cmd location"*) exit 42 ;;
esac
""")
    adb.chmod(0o755)
    (root / "probe-evidence").mkdir()
    for failure in ("none", "rule", "leak"):
        (root / "denied").unlink(missing_ok=True)
        (root / "calls").write_text("")
        result = subprocess.run(
            ["bash", str(Path("tools/android_smoke.sh").resolve()), "fixture.apk",
             "com.example.convoy_mesh.outdoor"], cwd=root, capture_output=True,
            env=dict(os.environ, PATH=tmp+":"+os.environ["PATH"], FAIL=failure,
                     CANDIDATE_EGRESS_PROBE=str(Path("tools/wifi39_api35_probe.sh").resolve())))
        calls = (root / "calls").read_text()
        assert result.returncode != 0 and "am start" not in calls
        assert ("shell cmd location" in calls) == (failure == "none")
        for family in ("iptables", "ip6tables"):
            assert f"{family} -w -C OUTPUT -m owner --uid-owner 10123 -j REJECT" in calls
print("PASS pre-launch UID isolation, missing IPv6 rule and IPv6 leak")

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    token = "phc_fixture_not_a_project_330212"
    fingerprint = hashlib.sha256(token.encode()).hexdigest()
    for name, script in (("git", "echo fixture"),
                         ("flutter", 'test -z "$CONVOY_LAB_POSTHOG_TOKEN$CONVOY_EU_330212_TOKEN_SHA256" || exit 1; touch invoked')):
        stub = root / name
        stub.write_text("#!/bin/sh\n" + script + "\n")
        stub.chmod(0o755)
    (root / "pubspec.yaml").write_text("version: 0.7.7-outdoor+44\n")
    for supplied, reference, allowed in (
        (token, "", True), (token, fingerprint, True),
        (token, "bad", False), (token, "0"*64, False),
        ("", "", False), ("invalid", "", False),
        ("phc_synthetic_invalid_for_release", "", False),
    ):
        (root / "invoked").unlink(missing_ok=True)
        result = subprocess.run(
            ["bash", str(Path("tools/wifi40_release_build.sh").resolve()), "private-p9-eu-330212"],
            cwd=root, capture_output=True, text=True,
            env=dict(PATH=tmp+":"+os.environ["PATH"], RUNNER_TEMP=tmp, SOURCE_COMMIT="fixture",
                     EXPECTED_VERSION_CODE="44", CONVOY_LAB_POSTHOG_TOKEN=supplied,
                     CONVOY_EU_330212_TOKEN_SHA256=reference))
        assert (result.returncode == 0) == allowed
        assert (root / "invoked").exists() == allowed
        assert not list(root.glob("convoy-wifi40-defines.*"))
        assert all(v not in result.stdout+result.stderr for v in (token, fingerprint))
print("PASS EU token validation and optional independent reference (7 stub cases)")
