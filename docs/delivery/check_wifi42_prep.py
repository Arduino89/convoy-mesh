"""Offline dual-evidence gate, APK payload/signing invariance, and Site promotion fixtures."""
import copy
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

import yaml


REPO = Path(__file__).resolve().parents[2]
BRANCH = "experiment/wifi-direct-offline-lab-20261121"
REPOSITORY = "Arduino89/convoy-mesh"
REQUEST = ".github/convoy-wifi42-signing-request.json"
EXAMPLE_REQUEST = REPO / "docs/delivery/convoy-wifi42-signing-request.json.example"
GATE = REPO / "tools/wifi42_delivery_gate.sh"
PAYLOAD_TOOL = REPO / "tools/apk_payload_sha256.py"

pins = dict(re.findall(r"^([a-z0-9_]+)=([A-Za-z0-9./_-]+)$", GATE.read_text(), re.M))
source = pins["source"]
run = pins["run"]
job = pins["job"]
attempt = pins["attempt"]
prov_id = pins["provenance_artifact_id"]
fail_id = pins["failure_artifact_id"]
rec_wf = pins["recovery_workflow_sha"]
rec_run = pins["recovery_run"]
rec_job = pins["recovery_job"]
rec_attempt = pins["recovery_attempt"]
rec_art_id = pins["recovery_artifact_id"]
rec_apk_sha = pins["recovery_apk_sha256"]
expected_payload = pins["expected_payload_sha256"]

workflow = yaml.load(
    (REPO / ".github/workflows/wifi42-owner-signing.yml").read_text(),
    Loader=yaml.BaseLoader,
)
assert workflow["on"] == {"push": {"branches": [BRANCH], "paths": [REQUEST]}}
protected = workflow["jobs"]["sign-and-upgrade"]
assert protected["environment"] == "convoy-beta-signing"
assert [
    step["with"]["path"]
    for step in protected["steps"]
    if "upload-artifact" in step.get("uses", "")
] == ["signed-42-receipt.json"]
for step in protected["steps"]:
    if script := step.get("run") or step.get("with", {}).get("script"):
        subprocess.run(["bash", "-n"], input=script, text=True, check=True)
subprocess.run(["bash", "-n", str(GATE)], check=True)
subprocess.run(["bash", "-n", str(REPO / "tools/wifi39_private_delivery.sh")], check=True)

example = json.loads(EXAMPLE_REQUEST.read_text())
assert example == {
    "source_sha": source,
    "run": run,
    "ci_attempt": int(attempt),
    "outdoor_recovery_run": rec_run,
    "outdoor_recovery_attempt": int(rec_attempt),
    "outdoor_recovery_workflow_sha": rec_wf,
    "expected_payload_sha256": expected_payload,
    "owner_authorized": False,
    "cloud_gate_comment": None,
    "cloud_mode": "cloud-off-42",
}
installed_request = REPO / REQUEST
if installed_request.exists():
    actual_req = json.loads(installed_request.read_text())
    superseded = actual_req.pop("supersedes_signing_job", None)
    assert superseded is None or type(superseded) is int and superseded > 0
    assert actual_req["owner_authorized"] is True
    assert re.fullmatch(r"[1-9][0-9]*", str(actual_req["cloud_gate_comment"] or ""))
    assert actual_req == (
        example
        | {
            "owner_authorized": True,
            "cloud_gate_comment": actual_req["cloud_gate_comment"],
        }
    )

approval = f"CM42-P9-PRIVATE-APK APPROVO +42 CLOUD OFF {source}"
ci_valid_steps = (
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
    "Preserve Wi-Fi LAB smoke failure evidence",
)
rec_required_steps = (
    "Restore reviewed Gradle dependencies",
    "Restore reviewed Gradle wrapper",
    "Require both exact Gradle cache hits",
    "Build exact private-42 Release",
    "Verify Release identity and record input APK",
    "Exercise Wi-Fi LAB and Outdoor on API 35",
    "Record verified Outdoor APK",
    "Capture AVD and host diagnostics",
    "Upload smoke evidence only",
)
badging_text = (
    "package: name='com.example.convoy_mesh.outdoor' versionCode='42' versionName='0.7.7-outdoor'\n"
    "sdkVersion:'24'\n"
    "targetSdkVersion:'36'\n"
    "application-label:'Convoy Outdoor LAB'\n"
    "native-code: 'arm64-v8a' 'armeabi-v7a' 'x86_64'\n"
)

base_state = {
    "api": {
        f"repos/{REPOSITORY}/issues/comments/123": {
            "issue_url": f"https://api.github.com/repos/{REPOSITORY}/issues/10",
            "user": {"login": "Arduino89"},
            "body": approval,
            "performed_via_github_app": None,
        },
        f"repos/{REPOSITORY}/actions/runs/{run}": {
            "id": int(run),
            "head_sha": source,
            "head_branch": BRANCH,
            "status": "completed",
            "conclusion": "failure",
            "run_attempt": int(attempt),
            "path": ".github/workflows/android-debug.yml",
        },
        f"repos/{REPOSITORY}/actions/runs/{run}/attempts/{attempt}/jobs": {
            "jobs": [
                {
                    "id": int(job),
                    "name": "build",
                    "status": "completed",
                    "conclusion": "failure",
                    "steps": [
                        {"name": name, "status": "completed", "conclusion": "success"}
                        for name in ci_valid_steps
                    ]
                    + [
                        {
                            "name": "Exercise Wi-Fi LAB and Outdoor on API 35",
                            "status": "completed",
                            "conclusion": "failure",
                        },
                        {
                            "name": "Upload APK artifact",
                            "status": "completed",
                            "conclusion": "skipped",
                        },
                    ],
                },
                {
                    "id": 149746273519,
                    "name": "android-emulator-smoke",
                    "status": "completed",
                    "conclusion": "skipped",
                    "steps": [],
                },
            ],
        },
        f"repos/{REPOSITORY}/actions/runs/{run}/artifacts": {
            "artifacts": [
                {
                    "id": int(prov_id),
                    "name": "convoy-build-provenance",
                    "expired": False,
                    "size_in_bytes": 10290,
                },
                {
                    "id": int(fail_id),
                    "name": "convoy-wifi-smoke-failure",
                    "expired": False,
                    "size_in_bytes": 459,
                },
            ]
        },
        f"repos/{REPOSITORY}/actions/runs/{rec_run}": {
            "id": int(rec_run),
            "head_sha": rec_wf,
            "head_branch": BRANCH,
            "status": "completed",
            "conclusion": "success",
            "run_attempt": int(rec_attempt),
            "path": ".github/workflows/wifi42-outdoor-recovery.yml",
        },
        f"repos/{REPOSITORY}/actions/runs/{rec_run}/attempts/{rec_attempt}/jobs": {
            "jobs": [
                {
                    "id": int(rec_job),
                    "name": "outdoor",
                    "status": "completed",
                    "conclusion": "success",
                    "steps": [
                        {"name": name, "status": "completed", "conclusion": "success"}
                        for name in rec_required_steps
                    ],
                }
            ]
        },
        f"repos/{REPOSITORY}/actions/runs/{rec_run}/artifacts": {
            "artifacts": [
                {
                    "id": int(rec_art_id),
                    "name": "convoy-wifi42-outdoor-evidence",
                    "expired": False,
                    "size_in_bytes": 1216980,
                }
            ]
        },
    },
    "downloads": {
        f"{run}:convoy-build-provenance": {
            "checkout-sha.txt": f"{source}\n",
            "install-policy.txt": (
                "Outdoor +42 private-profile Release smoke. P9 on, cloud off. "
                "The CI key differs from the permanent beta certificate.\n"
            ),
            "apk-badging.txt": badging_text,
        },
        f"{rec_run}:convoy-wifi42-outdoor-evidence": {
            "outdoor-evidence/receipt.json": json.dumps(
                {
                    "source_sha": source,
                    "workflow_sha": rec_wf,
                    "run": rec_run,
                    "attempt": int(rec_attempt),
                    "profile": "private-42",
                    "api": 35,
                    "apk_sha256": rec_apk_sha,
                    "payload_sha256": expected_payload,
                }
            ),
            "outdoor-evidence/apk.sha256": f"{rec_apk_sha}  app-release.apk\n",
            "outdoor-evidence/payload.sha256": f"{expected_payload}\n",
            "outdoor-evidence/badging.txt": badging_text,
            "emulator-artifacts/result.txt": "PASS: exact APK/build stamp and clean-install location request passed\n",
            "emulator-artifacts/shared-outing.txt": (
                "PASS: P9 Release shows both Outdoor modes, starts shared only after explicit choice and stops its runtime.\n"
            ),
        },
    },
}

request_valid = example | {"owner_authorized": True, "cloud_gate_comment": "123"}

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / ".github").mkdir()
    gh = root / "gh"
    gh.write_text(
        "#!/usr/bin/env python3\n"
        "import json, sys\n"
        "from pathlib import Path\n"
        "state = json.loads(Path('state.json').read_text())\n"
        "if sys.argv[1] == 'api':\n"
        "    print(json.dumps(state['api'][sys.argv[2]]))\n"
        "elif sys.argv[1:3] == ['run', 'download']:\n"
        "    run_id = sys.argv[3]\n"
        "    name = sys.argv[sys.argv.index('--name') + 1]\n"
        "    dest = Path(sys.argv[sys.argv.index('--dir') + 1])\n"
        "    files = state['downloads'][f'{run_id}:{name}']\n"
        "    for rel, content in files.items():\n"
        "        target = dest / rel\n"
        "        target.parent.mkdir(parents=True, exist_ok=True)\n"
        "        target.write_text(content)\n"
        "else:\n"
        "    raise SystemExit(2)\n"
    )
    gh.chmod(0o755)
    output = root / "output"
    env = dict(
        os.environ,
        GITHUB_REPOSITORY=REPOSITORY,
        GITHUB_REF_NAME=BRANCH,
        GITHUB_OUTPUT=str(output),
        RUNNER_TEMP=str(root),
        PATH=f"{root}:{os.environ['PATH']}",
    )

    k_comment = f"repos/{REPOSITORY}/issues/comments/123"
    k_ci_run = f"repos/{REPOSITORY}/actions/runs/{run}"
    k_ci_jobs = f"repos/{REPOSITORY}/actions/runs/{run}/attempts/{attempt}/jobs"
    k_ci_arts = f"repos/{REPOSITORY}/actions/runs/{run}/artifacts"
    k_rec_run = f"repos/{REPOSITORY}/actions/runs/{rec_run}"
    k_rec_jobs = f"repos/{REPOSITORY}/actions/runs/{rec_run}/attempts/{rec_attempt}/jobs"
    k_rec_arts = f"repos/{REPOSITORY}/actions/runs/{rec_run}/artifacts"
    d_prov = f"{run}:convoy-build-provenance"
    d_rec = f"{rec_run}:convoy-wifi42-outdoor-evidence"

    cases = (
        ("exact user and dual CI+recovery evidence", {}, None, True),
        ("owner flag missing", {"owner_authorized": False}, None, False),
        ("old cloud exception", {"cloud_mode": "pending-owner-exception-41"}, None, False),
        ("wrong CI attempt", {"ci_attempt": int(attempt) + 1}, None, False),
        ("other source in request", {"source_sha": "a" * 40}, None, False),
        ("other recovery run in request", {"outdoor_recovery_run": "48720841768"}, None, False),
        ("other recovery workflow sha in request", {"outdoor_recovery_workflow_sha": "b" * 40}, None, False),
        ("other payload sha in request", {"expected_payload_sha256": "c" * 64}, None, False),
        ("app comment", {}, lambda s: s["api"][k_comment].update(performed_via_github_app={"id": 1}), False),
        ("non-owner comment", {}, lambda s: s["api"][k_comment].update(user={"login": "other"}), False),
        ("wrong version in comment", {}, lambda s: s["api"][k_comment].update(body=approval.replace("+42", "+41")), False),
        ("original CI rewritten as success", {}, lambda s: s["api"][k_ci_run].update(conclusion="success"), False),
        (
            "original CI Outdoor step skipped instead of failed",
            {},
            lambda s: s["api"][k_ci_jobs]["jobs"][0]["steps"][-2].update(conclusion="skipped"),
            False,
        ),
        (
            "original CI has another failed step",
            {},
            lambda s: s["api"][k_ci_jobs]["jobs"][0]["steps"][3].update(conclusion="failure"),
            False,
        ),
        (
            "original CI valid step skipped",
            {},
            lambda s: s["api"][k_ci_jobs]["jobs"][0]["steps"][8].update(conclusion="skipped"),
            False,
        ),
        (
            "original CI unexpected skipped step",
            {},
            lambda s: s["api"][k_ci_jobs]["jobs"][0]["steps"].append(
                {"name": "Unexpected extra skipped check", "status": "completed", "conclusion": "skipped"}
            ),
            False,
        ),
        (
            "original CI failure artifact expired",
            {},
            lambda s: s["api"][k_ci_arts]["artifacts"][1].update(expired=True),
            False,
        ),
        (
            "original CI provenance source diverged",
            {},
            lambda s: s["downloads"][d_prov].update({"checkout-sha.txt": "d" * 40 + "\n"}),
            False,
        ),
        ("recovery run failed", {}, lambda s: s["api"][k_rec_run].update(conclusion="failure"), False),
        ("recovery workflow sha diverged", {}, lambda s: s["api"][k_rec_run].update(head_sha="e" * 40), False),
        (
            "recovery step skipped",
            {},
            lambda s: s["api"][k_rec_jobs]["jobs"][0]["steps"][-2].update(conclusion="skipped"),
            False,
        ),
        (
            "recovery artifact expired",
            {},
            lambda s: s["api"][k_rec_arts]["artifacts"][0].update(expired=True),
            False,
        ),
        (
            "recovery receipt profile diverged",
            {},
            lambda s: s["downloads"][d_rec].update(
                {
                    "outdoor-evidence/receipt.json": s["downloads"][d_rec][
                        "outdoor-evidence/receipt.json"
                    ].replace('"private-42"', '"public-test"')
                }
            ),
            False,
        ),
        (
            "recovery receipt source diverged",
            {},
            lambda s: s["downloads"][d_rec].update(
                {
                    "outdoor-evidence/receipt.json": s["downloads"][d_rec][
                        "outdoor-evidence/receipt.json"
                    ].replace(source, "f" * 40)
                }
            ),
            False,
        ),
        (
            "recovery payload file altered",
            {},
            lambda s: s["downloads"][d_rec].update({"outdoor-evidence/payload.sha256": "0" * 64 + "\n"}),
            False,
        ),
        (
            "recovery debuggable flag present",
            {},
            lambda s: s["downloads"][d_rec].update(
                {"outdoor-evidence/badging.txt": badging_text + "application-debuggable\n"}
            ),
            False,
        ),
        (
            "recovery shared-outing PASS marker missing",
            {},
            lambda s: s["downloads"][d_rec].update(
                {"emulator-artifacts/shared-outing.txt": "FAIL: shared outing missing\n"}
            ),
            False,
        ),
    )

    for name, changes, mutate, expected in cases:
        state = copy.deepcopy(base_state)
        if mutate:
            mutate(state)
        (root / "state.json").write_text(json.dumps(state))
        (root / REQUEST).write_text(json.dumps(request_valid | changes))
        output.write_text("")
        r = subprocess.run(["bash", str(GATE)], cwd=root, env=env, capture_output=True, text=True)
        assert (r.returncode == 0) == expected, f"{name}: rc={r.returncode} stderr={r.stderr}"
        out_text = output.read_text()
        assert (f"cloud_mode=cloud-off-42\n" in out_text) == expected, name
        assert (f"ci_job={job}\n" in out_text) == expected, name
        assert (f"outdoor_recovery_run={rec_run}\n" in out_text) == expected, name
        assert (f"outdoor_recovery_job={rec_job}\n" in out_text) == expected, name
        assert (f"expected_payload_sha256={expected_payload}\n" in out_text) == expected, name
        print("PASS gate", name)

    # APK payload fingerprint & pre/post-signing container invariance tests.
    pay_dir = root / "payload"
    pay_dir.mkdir()

    def build_apk(path, *, extra_files=(), so_compress=zipfile.ZIP_STORED, dex_byte=b"A"):
        with zipfile.ZipFile(path, "w") as zf:
            zf.writestr("AndroidManifest.xml", b"\x03\x00\x08\x00\x08\x00\x00\x00", compress_type=zipfile.ZIP_DEFLATED)
            zf.writestr("classes.dex", b"dex\n035\x00" + dex_byte * 64, compress_type=zipfile.ZIP_DEFLATED)
            zf.writestr(
                "META-INF/com/android/build/gradle/app-metadata.properties",
                b"appMetadataVersion=1.1\n",
                compress_type=zipfile.ZIP_DEFLATED,
            )
            zf.writestr("lib/arm64-v8a/libapp.so", b"\x7fELF" + b"B" * 4096, compress_type=so_compress)
            for fname, content in extra_files:
                zf.writestr(fname, content, compress_type=zipfile.ZIP_DEFLATED)

    raw_apk = pay_dir / "raw.apk"
    build_apk(raw_apk)
    digest_a = subprocess.check_output([sys.executable, str(PAYLOAD_TOOL), str(raw_apk)], text=True).strip()
    assert re.fullmatch(r"[0-9a-f]{64}", digest_a)
    subprocess.run([sys.executable, str(PAYLOAD_TOOL), "--verify-input", str(raw_apk), digest_a], check=True)

    # Order independence + v1 META-INF signature exclusion.
    reordered_v1 = pay_dir / "reordered_v1.apk"
    with zipfile.ZipFile(reordered_v1, "w") as zf:
        zf.writestr("META-INF/MANIFEST.MF", b"Manifest-Version: 1.0\n", compress_type=zipfile.ZIP_DEFLATED)
        zf.writestr("META-INF/CERT.SF", b"Signature-Version: 1.0\n", compress_type=zipfile.ZIP_DEFLATED)
        zf.writestr("META-INF/CERT.RSA", b"\x30\x82\x01\x00", compress_type=zipfile.ZIP_DEFLATED)
        zf.writestr("lib/arm64-v8a/libapp.so", b"\x7fELF" + b"B" * 4096, compress_type=zipfile.ZIP_STORED)
        zf.writestr(
            "META-INF/com/android/build/gradle/app-metadata.properties",
            b"appMetadataVersion=1.1\n",
            compress_type=zipfile.ZIP_DEFLATED,
        )
        zf.writestr("classes.dex", b"dex\n035\x00" + b"A" * 64, compress_type=zipfile.ZIP_DEFLATED)
        zf.writestr("AndroidManifest.xml", b"\x03\x00\x08\x00\x08\x00\x00\x00", compress_type=zipfile.ZIP_DEFLATED)
    assert subprocess.check_output([sys.executable, str(PAYLOAD_TOOL), str(reordered_v1)], text=True).strip() == digest_a
    subprocess.run(
        [sys.executable, str(PAYLOAD_TOOL), "--verify-signed", str(raw_apk), str(reordered_v1), digest_a],
        check=True,
    )

    # Negative controls on payload_sha256 & --verify-signed.
    recompressed = pay_dir / "recompressed.apk"
    build_apk(recompressed, so_compress=zipfile.ZIP_DEFLATED)
    # Same uncompressed payload hash (documented limit of payload_sha256 alone), caught by --verify-signed!
    assert subprocess.check_output([sys.executable, str(PAYLOAD_TOOL), str(recompressed)], text=True).strip() == digest_a
    assert (
        subprocess.run(
            [sys.executable, str(PAYLOAD_TOOL), "--verify-signed", str(raw_apk), str(recompressed), digest_a],
            capture_output=True,
        ).returncode
        != 0
    )

    tampered_dex = pay_dir / "tampered_dex.apk"
    build_apk(tampered_dex, dex_byte=b"Z")
    r_mismatch = subprocess.run(
        [sys.executable, str(PAYLOAD_TOOL), "--verify-input", str(tampered_dex), digest_a],
        capture_output=True,
        text=True,
    )
    assert r_mismatch.returncode != 0 and "prefix=classes.dex" in r_mismatch.stderr

    extra_meta = pay_dir / "extra_meta.apk"
    build_apk(extra_meta, extra_files=(("META-INF/unauthenticated.txt", b"injected"),))
    assert (
        subprocess.run(
            [sys.executable, str(PAYLOAD_TOOL), "--verify-signed", str(raw_apk), str(extra_meta), digest_a],
            capture_output=True,
        ).returncode
        != 0
    )
    # Unchanged container bytes (no re-signing performed) must be rejected.
    same_copy = pay_dir / "same_copy.apk"
    shutil.copyfile(raw_apk, same_copy)
    assert (
        subprocess.run(
            [sys.executable, str(PAYLOAD_TOOL), "--verify-signed", str(raw_apk), str(same_copy), digest_a],
            capture_output=True,
        ).returncode
        != 0
    )
    # Missing classes.dex must be rejected.
    no_dex = pay_dir / "no_dex.apk"
    with zipfile.ZipFile(no_dex, "w") as zf:
        zf.writestr("AndroidManifest.xml", b"\x03\x00")
    assert subprocess.run([sys.executable, str(PAYLOAD_TOOL), str(no_dex)], capture_output=True).returncode != 0
    print("PASS payload fingerprint and container invariance controls")

    # If Android SDK build-tools and platform jar are present, also exercise real aapt + zipalign + apksigner + ConvoyApkCertificate.
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or "/opt/android-sdk"
    build_tools_root = Path(sdk) / "build-tools"
    platform_jars = sorted((Path(sdk) / "platforms").glob("android-*/android.jar"))
    if build_tools_root.is_dir() and platform_jars and shutil.which("keytool") and shutil.which("javac"):
        bt = sorted(build_tools_root.iterdir())[-1]
        manifest_xml = pay_dir / "AndroidManifest.xml"
        manifest_xml.write_text(
            '<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
            'package="com.example.convoy_mesh.outdoor" android:versionCode="42" android:versionName="0.7.7-outdoor">'
            '<uses-sdk android:minSdkVersion="24" android:targetSdkVersion="36"/>'
            '<application android:label="Convoy Outdoor LAB"/></manifest>'
        )
        manifest_apk = pay_dir / "manifest_only.apk"
        subprocess.run(
            [str(bt / "aapt"), "package", "-f", "-M", str(manifest_xml), "-I", str(platform_jars[-1]), "-F", str(manifest_apk)],
            check=True,
        )
        with zipfile.ZipFile(manifest_apk) as mz:
            binary_manifest = mz.read("AndroidManifest.xml")
        sdk_raw = pay_dir / "sdk_raw.apk"
        with zipfile.ZipFile(sdk_raw, "w") as zf:
            zf.writestr("AndroidManifest.xml", binary_manifest, compress_type=zipfile.ZIP_DEFLATED)
            zf.writestr("classes.dex", b"dex\n035\x00" + b"A" * 64, compress_type=zipfile.ZIP_DEFLATED)
            zf.writestr(
                "META-INF/com/android/build/gradle/app-metadata.properties",
                b"appMetadataVersion=1.1\n",
                compress_type=zipfile.ZIP_DEFLATED,
            )
            zf.writestr("lib/arm64-v8a/libapp.so", b"\x7fELF" + b"B" * 4096, compress_type=zipfile.ZIP_STORED)
        sdk_digest = subprocess.check_output([sys.executable, str(PAYLOAD_TOOL), str(sdk_raw)], text=True).strip()
        aligned = pay_dir / "aligned.apk"
        subprocess.run([str(bt / "zipalign"), "-P", "16", "4", str(sdk_raw), str(aligned)], check=True)
        for alias in ("ci", "owner"):
            subprocess.run(
                [
                    "keytool",
                    "-genkeypair",
                    "-storetype",
                    "PKCS12",
                    "-keystore",
                    str(pay_dir / f"{alias}.p12"),
                    "-alias",
                    "convoy-beta",
                    "-keyalg",
                    "RSA",
                    "-keysize",
                    "2048",
                    "-validity",
                    "2",
                    "-dname",
                    f"CN={alias}",
                    "-storepass",
                    "fixturepass",
                ],
                check=True,
                capture_output=True,
            )
        owner_der = pay_dir / "owner.der"
        subprocess.run(
            [
                "keytool",
                "-exportcert",
                "-storetype",
                "PKCS12",
                "-keystore",
                str(pay_dir / "owner.p12"),
                "-alias",
                "convoy-beta",
                "-storepass",
                "fixturepass",
                "-file",
                str(owner_der),
            ],
            check=True,
            capture_output=True,
        )
        owner_cert_sha = hashlib.sha256(owner_der.read_bytes()).hexdigest()
        ci_signed = pay_dir / "ci_signed.apk"
        owner_signed = pay_dir / "owner_signed.apk"
        subprocess.run(
            [
                str(bt / "apksigner"),
                "sign",
                "--ks",
                str(pay_dir / "ci.p12"),
                "--ks-pass",
                "pass:fixturepass",
                "--out",
                str(ci_signed),
                str(aligned),
            ],
            check=True,
        )
        subprocess.run(
            [
                str(bt / "apksigner"),
                "sign",
                "--ks",
                str(pay_dir / "owner.p12"),
                "--ks-pass",
                "pass:fixturepass",
                "--out",
                str(owner_signed),
                str(ci_signed),
            ],
            check=True,
        )
        subprocess.run([str(bt / "zipalign"), "-c", "-P", "16", "4", str(owner_signed)], check=True)
        subprocess.run(
            [sys.executable, str(PAYLOAD_TOOL), "--verify-signed", str(ci_signed), str(owner_signed), sdk_digest],
            check=True,
        )
        jar = bt / "lib" / "apksigner.jar"
        subprocess.run(["javac", "-cp", str(jar), "-d", str(pay_dir), str(REPO / "tools/ConvoyApkCertificate.java")], check=True)
        subprocess.run(
            ["java", "-cp", f"{jar}:{pay_dir}", "ConvoyApkCertificate", str(owner_signed), owner_cert_sha],
            check=True,
            capture_output=True,
        )
        assert (
            subprocess.run(
                ["java", "-cp", f"{jar}:{pay_dir}", "ConvoyApkCertificate", str(ci_signed), owner_cert_sha],
                capture_output=True,
            ).returncode
            != 0
        )
        print("PASS real Android SDK apksigner + zipalign + ConvoyApkCertificate re-sign invariance")

    # Private Site promotion & dual-evidence receipt validation fixture.
    material = b"fixture candidate only"
    digest = hashlib.sha256(material).hexdigest()
    old = "a" * 64
    dist = root / "dist"
    parts = dist / "beta42-5-1"
    parts.mkdir(parents=True)
    (parts / "part-00").write_bytes(material)
    (dist / "index.html").write_text(
        f"<main>Convoy +41 dalla +40 59,8 MB {old}"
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
        input=script,
        cwd=root,
        text=True,
        check=True,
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

    # Validate +42 stage jq receipt expression against dual-evidence receipt & tampering.
    jq_filter = source_text.split("--argjson ci_attempt \"${CI_ATTEMPT:-1}\" \\\n  '", 1)[1].split(
        "' \"$receipt\"", 1
    )[0]
    receipt_42 = {
        "source_sha": source,
        "ci_run": run,
        "ci_attempt": int(attempt),
        "ci_job": int(job),
        "ci_conclusion": "failure",
        "ci_failed_step": "Exercise Wi-Fi LAB and Outdoor on API 35",
        "outdoor_recovery_run": rec_run,
        "outdoor_recovery_attempt": int(rec_attempt),
        "outdoor_recovery_job": int(rec_job),
        "outdoor_recovery_workflow_sha": rec_wf,
        "outdoor_recovery_apk_sha256": rec_apk_sha,
        "cloud_gate_mode": "cloud-off-42",
        "cloud_gate_comment": "123",
        "signing_run": "99999",
        "attempt": "1",
        "signing_job": 88888,
        "package": "com.example.convoy_mesh.outdoor",
        "version_name": "0.7.7-outdoor",
        "version_code": 42,
        "build_type": "release",
        "abis": ["arm64-v8a", "armeabi-v7a", "x86_64"],
        "certificate_sha256": "dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965",
        "pre_sign_apk_sha256": rec_apk_sha,
        "payload_sha256": expected_payload,
        "apk_sha256": digest,
        "apk_bytes": len(material),
        "upgrade_api": 35,
        "wifi_positions_enabled": True,
        "shared_outing_enabled": True,
        "downgrade_rejected": True,
        "diagnostics_cloud_available": False,
        "legacy_cloud_configured": False,
        "upgrade_egress_denied": True,
    }
    jq_env = dict(
        os.environ,
        EXPECTED_CERT="dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965",
        OUTDOOR_RECOVERY_RUN=rec_run,
        OUTDOOR_RECOVERY_ATTEMPT=rec_attempt,
        OUTDOOR_RECOVERY_JOB=rec_job,
        OUTDOOR_RECOVERY_WORKFLOW_SHA=rec_wf,
        EXPECTED_PAYLOAD_SHA256=expected_payload,
    )
    for r_label, r_mut, r_ok in (
        ("valid dual receipt", {}, True),
        ("tampered payload in receipt", {"payload_sha256": "0" * 64}, False),
        ("falsified ci_conclusion in receipt", {"ci_conclusion": "success"}, False),
        ("wrong recovery job in receipt", {"outdoor_recovery_job": 111}, False),
    ):
        receipt_file = root / "test-receipt.json"
        receipt_file.write_text(json.dumps(receipt_42 | r_mut))
        res = subprocess.run(
            [
                "jq",
                "-e",
                "--arg",
                "source",
                source,
                "--arg",
                "run",
                "99999",
                "--arg",
                "attempt",
                "1",
                "--argjson",
                "version",
                "42",
                "--arg",
                "ci",
                run,
                "--arg",
                "mode",
                "cloud-off-42",
                "--arg",
                "comment",
                "123",
                "--argjson",
                "ci_attempt",
                attempt,
                jq_filter,
                str(receipt_file),
            ],
            env=jq_env,
            capture_output=True,
        )
        assert (res.returncode == 0) == r_ok, r_label
    print("PASS Site stage keeps separate +41 page, receipt, stream and validates +42 dual receipt")

# Distinguish an unavailable emulator from application or APK failures.
steps = protected["steps"]
classify = next(step for step in steps if step.get("id") == "classify_upgrade")["run"]
require = next(step for step in steps if step.get("name") == "Require verified signed upgrade outcome")["run"]
smoke = REPO / "tools/wifi42_signed_upgrade_smoke.sh"
for case, status, retry in (
    ("pass", 0, False),
    ("adb-offline", 1, True),
    ("assertion", 5, False),
    ("checksum", 1, False),
):
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        adb = root / "adb"
        adb.write_text('#!/bin/sh\nif [ "$TEST_CASE" = adb-offline ]; then exit 1; fi\necho 1\n')
        adb.chmod(0o755)
        tools = root / "tools"
        tools.mkdir()
        (tools / "android_require_root.sh").write_text('test "$TEST_CASE" != adb-offline\n')
        (tools / "wifi39_api35_probe.sh").write_text("exit 0\n")
        (tools / "android_wifi23_signed_upgrade.sh").write_text(
            'if [ "$TEST_CASE" = assertion ]; then exit 5; fi\n'
            'test "$UPGRADE_RELEASE_BASELINE:$UPGRADE_RELEASE_CANDIDATE:'
            '$EXPECTED_PRIVATE_DIAGNOSTICS:$EXPECTED_WIFI_POSITION_FLAG" = true:true:true:true\n'
        )
        apk = root / "Convoy-Outdoor-Beta-42.apk"
        apk.write_bytes(b"fixture")
        digest = hashlib.sha256(b"fixture").hexdigest() if case != "checksum" else "0" * 64
        (root / "signed-42.sha256").write_text(f"{digest}  {apk.name}\n")
        env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", RUNNER_TEMP=work, TEST_CASE=case)
        result = subprocess.run(["bash", str(smoke)], cwd=root, env=env, capture_output=True)
        assert result.returncode == status, case
        assert (root / "convoy42-upgrade/adb-lost").exists() == retry, case
        if status:
            recovery = subprocess.run(["bash", "-c", classify], cwd=root, env=env, capture_output=True)
            assert (recovery.returncode == 0) == retry, case
        verdict_env = dict(env, FIRST_OUTCOME="failure" if status else "success",
                           RETRY_OUTCOME="success" if retry else "skipped")
        verdict = subprocess.run(["bash", "-c", require], cwd=root, env=verdict_env, capture_output=True)
        assert (verdict.returncode == 0) == (not status or retry), case
        print("PASS signed upgrade recovery:", case)
