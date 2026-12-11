"""Offline gate and private Site promotion fixtures, without keys or APKs."""
import copy
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

import yaml


REPO = Path(__file__).resolve().parents[2]
BRANCH = "experiment/wifi-direct-offline-lab-20261121"
REPOSITORY = "Arduino89/convoy-mesh"
REQUEST = ".github/convoy-wifi42-signing-request.json"
GATE = REPO / "tools/wifi42_delivery_gate.sh"
pins = dict(re.findall(r"^(source|run|job|attempt)=(\w+)$", GATE.read_text(), re.M))
source, run, job, attempt = (pins[k] for k in ("source", "run", "job", "attempt"))
workflow = yaml.load(
    (REPO / ".github/workflows/wifi42-owner-signing.yml").read_text(),
    Loader=yaml.BaseLoader,
)
assert workflow["on"] == {"push": {"branches": [BRANCH], "paths": [REQUEST]}}
assert not (REPO / REQUEST).exists(), "Run this fixture before the owner gate"
protected = workflow["jobs"]["sign-and-upgrade"]
assert protected["environment"] == "convoy-beta-signing"
assert [step["with"]["path"] for step in protected["steps"]
        if "upload-artifact" in step.get("uses", "")] == ["signed-42-receipt.json"]
for step in protected["steps"]:
    if script := step.get("run") or step.get("with", {}).get("script"):
        subprocess.run(["bash", "-n"], input=script, text=True, check=True)

approval = f"CM42-P9-PRIVATE-APK APPROVO +42 CLOUD OFF {source}"
api_responses = {
    f"repos/{REPOSITORY}/issues/comments/123": {
        "issue_url": f"https://api.github.com/repos/{REPOSITORY}/issues/10",
        "user": {"login": "Arduino89"}, "body": approval,
        "performed_via_github_app": None,
    },
    f"repos/{REPOSITORY}/actions/runs/{run}": {
        "head_sha": source, "head_branch": BRANCH, "conclusion": "success",
        "run_attempt": int(attempt), "path": ".github/workflows/android-debug.yml",
    },
    f"repos/{REPOSITORY}/actions/runs/{run}/attempts/{attempt}/jobs": {
        "jobs": [{"id": int(job), "name": "build", "conclusion": "success", "steps": [
            {"name": name, "status": "completed", "conclusion": "success"}
            for name in ("Test", "Analyze", "Build Android candidate",
                         "Test native Wi-Fi Direct session guards",
                         "Verify APK identity, signature and compatibility",
                         "Exercise Wi-Fi LAB and Outdoor on API 35",
                         "Exercise Android MethodChannel invite on API 35")
        ]}],
    },
}
request = {"source_sha": source, "run": run, "ci_attempt": int(attempt),
           "owner_authorized": True, "cloud_mode": "cloud-off-42",
           "cloud_gate_comment": "123"}

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / ".github").mkdir()
    gh = root / "gh"
    gh.write_text("#!/usr/bin/env python3\nimport json,sys\n"
                  "from pathlib import Path\nassert sys.argv[1] == 'api'\n"
                  "print(json.dumps(json.loads(Path('api.json').read_text())[sys.argv[2]]))\n")
    gh.chmod(0o755)
    output = root / "output"
    env = dict(os.environ, GITHUB_REPOSITORY=REPOSITORY, GITHUB_REF_NAME=BRANCH,
               GITHUB_OUTPUT=str(output), PATH=f"{root}:{os.environ['PATH']}")
    cases = (
        ("exact user and completed CI", {}, None, True),
        ("owner flag missing", {"owner_authorized": False}, None, False),
        ("old cloud exception", {"cloud_mode": "pending-owner-exception-41"}, None, False),
        ("wrong attempt", {"ci_attempt": int(attempt) + 1}, None, False),
        ("other source", {"source_sha": "a" * 40}, None, False),
        ("app comment", {}, lambda c: c[0].update(performed_via_github_app={"id": 1}), False),
        ("wrong version in comment", {}, lambda c: c[0].update(body=approval.replace("+42", "+41")), False),
        ("failed CI", {}, lambda c: c[1].update(conclusion="failure"), False),
        ("missing smoke", {}, lambda c: c[2]["jobs"][0]["steps"].pop(), False),
    )
    for name, changes, mutate, expected in cases:
        state = copy.deepcopy(api_responses)
        if mutate:
            mutate(list(state.values()))
        (root / "api.json").write_text(json.dumps(state))
        (root / REQUEST).write_text(json.dumps(request | changes))
        output.write_text("")
        r = subprocess.run(["bash", str(GATE)], cwd=root, env=env, capture_output=True)
        assert (r.returncode == 0) == expected, name
        assert (f"cloud_mode=cloud-off-42\n" in output.read_text()) == expected, name
        print("PASS gate", name)

    material = b"fixture candidate only"
    digest = hashlib.sha256(material).hexdigest()
    old = "a" * 64
    dist = root / "dist"
    parts = dist / "beta42-5-1"
    parts.mkdir(parents=True)
    (parts / "part-00").write_bytes(material)
    (dist / "index.html").write_text(
        f'<main>Convoy +41 dalla +40 59,8 MB {old}'
        '<a href="/download/Convoy-Outdoor-Beta-41.apk"></a></main>'
        '<script src="download.js?v=41"></script>'
    )
    (dist / "receipt.json").write_text(json.dumps({"apk_sha256": old, "version_code": 41}))
    (dist / "download.js").write_text(
        f"const expectedSize = 41; const expectedDigest = '{old}';"
        "fetch('beta41-4-1/part-' + '00'); "
        "const name = 'Convoy-Outdoor-Beta-41.apk'; "
        "navigator.serviceWorker.register('/apk-download-worker.js?v=41');"
    )
    (dist / "apk-download-worker.js").write_text(
        'const parts = [];\nconst filename = "Convoy-Outdoor-Beta-41.apk";\n'
        "const prefix = '/download/';"
    )
    source_text = (REPO / "tools/wifi39_private_delivery.sh").read_text()
    script = source_text.split("<<'PY'\n", 1)[1].split("\nPY\n", 1)[0]
    subprocess.run(
        ["python3", "-", digest, str(len(material)), "dist/beta42-5-1", old, "42", "41"],
        input=script, cwd=root, text=True, check=True,
    )
    assert "/beta41/" in (dist / "index.html").read_text()
    assert digest in (dist / "download.js").read_text()
    assert "beta42-5-1/part-00" in (dist / "apk-download-worker.js").read_text()
    assert json.loads((dist / "beta41" / "receipt.json").read_text())["apk_sha256"] == old
    assert "/beta41/download/Convoy-Outdoor-Beta-41.apk" in (
        dist / "beta41" / "index.html"
    ).read_text()
    assert "fetch('/beta41-4-1/part-'" in (dist / "beta41" / "download.js").read_text()
    assert "'/beta41/download/'" in (dist / "beta41" / "apk-download-worker.js").read_text()
    for path in dist.rglob("*.js"):
        subprocess.run(["node", "--check", str(path)], check=True)
    print("PASS Site stage keeps separate +41 page, receipt and stream")
