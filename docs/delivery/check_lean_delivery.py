"""Executable verification suite for Convoy Mesh Lean Delivery (+43+).

Exercises with real Android SDK tools (aapt, zipalign, apksigner, ConvoyApkCertificate),
real OpenSSL CMS AES-256-GCM + RSA-OAEP cryptography, and local Git repositories:
  1. Single-build candidate recovery and permanent signing without recompilation.
  2. ADB transport loss recovery on the exact same signed APK (in-run AVD retry AND
     cross-run upgrade-only resume without KEYSTORE secrets or Sites lease).
  3. Sites unavailability preservation + isolated deliver-sites retry + multi-hop
     (+41 -> +42 -> +43 -> +44) rollback page/worker/stream integrity.
  4. Fail-closed rejection of wrong/expired hash, certificate, receipt, baseline,
     authority (including replayed +42 consent), and transport X.509 expiry.
  5. Zero promotion before gates (candidate_tested and signed_unvalidated refused)
     and workflow trigger filter inertness across the two Lean workflows.
"""
import base64
import copy
import fnmatch
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile

import yaml


REPO = Path(__file__).resolve().parents[2]
BRANCH = "experiment/wifi-direct-offline-lab-20261121"
REPOSITORY = "Arduino89/convoy-mesh"
LEAN_SCRIPT = REPO / "tools/convoy_lean_delivery.sh"
UPGRADE_SMOKE = REPO / "tools/convoy_signed_upgrade_smoke.sh"
RELEASE_BUILD = REPO / "tools/wifi40_release_build.sh"
UPGRADE_CORE = REPO / "tools/android_wifi23_signed_upgrade.sh"
PAYLOAD_TOOL = REPO / "tools/apk_payload_sha256.py"
COMMITTED_TRANSPORT_PEM = REPO / "docs/delivery/convoy-transport-recipient.pem"
PINNED_TRANSPORT_SHA = "7f4441ae6dea4a2821c8b03d41ddcdad8bf19d7b543352155048fab39bb95921"
PINNED_OWNER_SHA = "dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965"


def run_cmd(cmd, *, env=None, cwd=None, check=True, input_text=None):
    proc = subprocess.run(
        cmd,
        env=env,
        cwd=cwd,
        input=input_text,
        text=True,
        capture_output=True,
        check=False,
    )
    if check and proc.returncode != 0:
        raise RuntimeError(
            f"Command failed ({proc.returncode}): {cmd}\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
        )
    return proc


# ---------------------------------------------------------------------------
# 0. Syntax, committed X.509 transport cert, and workflow trigger filter audit
# ---------------------------------------------------------------------------
for shell_script in (LEAN_SCRIPT, UPGRADE_SMOKE, RELEASE_BUILD, UPGRADE_CORE):
    run_cmd(["bash", "-n", str(shell_script)])

cand_wf = yaml.load(
    (REPO / ".github/workflows/convoy-beta-candidate.yml").read_text(),
    Loader=yaml.BaseLoader,
)
deliv_wf = yaml.load(
    (REPO / ".github/workflows/convoy-beta-delivery.yml").read_text(),
    Loader=yaml.BaseLoader,
)

assert cand_wf["on"] == {
    "push": {"branches": [BRANCH], "paths": [".github/convoy-beta-candidate-request.json"]}
}
assert deliv_wf["on"] == {
    "push": {"branches": [BRANCH], "paths": [".github/convoy-beta-delivery-request.json"]}
}
# Prior activations remain tracked. The review delta must never edit either request.
for phase in ("candidate", "delivery"):
    path = f".github/convoy-beta-{phase}-request.json"
    assert not run_cmd(["git","status","--porcelain","--",path],cwd=REPO).stdout.strip()

cand_raw = (REPO / ".github/workflows/convoy-beta-candidate.yml").read_text()
assert cand_raw.count("secrets.") == 2
release = cand_wf["jobs"]["release-candidate"]
assert release["environment"] == "convoy-beta-signing"
build = next(s for s in release["steps"] if s.get("name") == "Build universal Release candidate")
assert build["env"]["CONVOY_LAB_POSTHOG_TOKEN"] == "${{ steps.preflight.outputs.profile == 'private-p9-eu-330212' && secrets.CONVOY_LAB_POSTHOG_TOKEN || '' }}"
assert build["env"]["CONVOY_EU_330212_TOKEN_SHA256"] == "${{ steps.preflight.outputs.profile == 'private-p9-eu-330212' && secrets.CONVOY_EU_330212_TOKEN_SHA256 || '' }}"
assert "KEYSTORE" not in cand_raw and "RECIPIENT_PEM" not in cand_raw

deliv_job = deliv_wf["jobs"]["protected-delivery"]
assert deliv_job["environment"] == "convoy-beta-signing"
for wf in (cand_wf, deliv_wf):
    for job in wf["jobs"].values():
        for step in job["steps"]:
            if script := step.get("run") or step.get("with", {}).get("script"):
                run_cmd(["bash", "-n"], input_text=script)

# Verify KEYSTORE secrets are scoped exclusively to the single signing step, and Flutter/Gradle never run in delivery.
keystore_steps = [
    step.get("name")
    for step in deliv_job["steps"]
    if any("KEYSTORE" in k for k in (step.get("env") or {}))
]
assert keystore_steps == ["Sign exact tested candidate with pinned owner certificate"]
deliv_raw = (REPO / ".github/workflows/convoy-beta-delivery.yml").read_text()
assert "flutter-action" not in deliv_raw and "gradlew" not in deliv_raw

# Verify committed public transport X.509 certificate has no private key, matches DER SHA-256, and passes checkend.
pem_text = COMMITTED_TRANSPORT_PEM.read_text()
assert "PRIVATE KEY" not in pem_text and "BEGIN CERTIFICATE" in pem_text
der_bytes = subprocess.check_output(
    ["openssl", "x509", "-in", str(COMMITTED_TRANSPORT_PEM), "-outform", "DER"]
)
assert hashlib.sha256(der_bytes).hexdigest() == PINNED_TRANSPORT_SHA
run_cmd(["openssl", "x509", "-in", str(COMMITTED_TRANSPORT_PEM), "-checkend", "86400", "-noout"])

print("PASS static syntax, privilege isolation, and committed transport X.509 certificate audit")


# ---------------------------------------------------------------------------
# Helpers: Real Android SDK APKs, PKCS#12 keystores, RSA-3072 CMS cert, Mock gh
# ---------------------------------------------------------------------------
sdk_root = Path(os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or "/opt/android-sdk")
bt = sorted((sdk_root / "build-tools").iterdir())[-1]
android_jar = sorted((sdk_root / "platforms").glob("android-*/android.jar"))[-1]


def build_synthetic_apk(work_dir: Path, name: str, version_code: int, keystore: Path, ks_pass: str, *, debuggable=False, abis=("arm64-v8a", "armeabi-v7a", "x86_64")):
    mdir = work_dir / f"m_{name}"
    mdir.mkdir(parents=True, exist_ok=True)
    dbg_attr = ' android:debuggable="true"' if debuggable else ""
    (mdir / "AndroidManifest.xml").write_text(
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
        f'package="com.example.convoy_mesh.outdoor" android:versionCode="{version_code}" '
        'android:versionName="0.7.7-outdoor">'
        '<uses-sdk android:minSdkVersion="24" android:targetSdkVersion="36"/>'
        f'<application android:label="@string/app_name"{dbg_attr}/></manifest>'
    )
    res_values = mdir / "res/values"
    res_values.mkdir(parents=True, exist_ok=True)
    (res_values / "strings.xml").write_text('<resources><string name="app_name">Convoy Outdoor LAB</string></resources>')
    manifest_apk = mdir / "manifest.apk"
    run_cmd([str(bt / "aapt"), "package", "-f", "-M", str(mdir / "AndroidManifest.xml"), "-S", str(mdir / "res"), "-I", str(android_jar), "-F", str(manifest_apk)])
    with zipfile.ZipFile(manifest_apk) as zf:
        bin_manifest = zf.read("AndroidManifest.xml")
        res_arsc = zf.read("resources.arsc")
    raw_apk = mdir / "raw.apk"
    with zipfile.ZipFile(raw_apk, "w") as zf:
        zf.writestr("AndroidManifest.xml", bin_manifest, compress_type=zipfile.ZIP_DEFLATED)
        zf.writestr("resources.arsc", res_arsc, compress_type=zipfile.ZIP_STORED)
        zf.writestr("classes.dex", f"dex\n035\x00v{version_code}-{name}".encode() + b"X" * 128, compress_type=zipfile.ZIP_DEFLATED)
        for abi in abis:
            zf.writestr(f"lib/{abi}/libapp.so", b"\x7fELF" + f"{abi}-{version_code}".encode().ljust(4096, b"\x00"), compress_type=zipfile.ZIP_STORED)
    aligned_apk = mdir / "aligned.apk"
    run_cmd([str(bt / "zipalign"), "-P", "16", "4", str(raw_apk), str(aligned_apk)])
    out_apk = work_dir / name
    run_cmd([
        str(bt / "apksigner"), "sign",
        "--ks", str(keystore),
        "--ks-type", "PKCS12",
        "--ks-key-alias", "convoy-beta",
        "--ks-pass", f"pass:{ks_pass}",
        "--key-pass", f"pass:{ks_pass}",
        "--out", str(out_apk),
        str(aligned_apk),
    ])
    return out_apk


def make_pkcs12(path: Path, cn: str, password: str = "fixturepass") -> str:
    run_cmd([
        "keytool", "-genkeypair", "-storetype", "PKCS12",
        "-keystore", str(path), "-alias", "convoy-beta",
        "-keyalg", "RSA", "-keysize", "2048", "-validity", "2",
        "-dname", f"CN={cn}", "-storepass", password,
    ])
    der = path.with_suffix(".der")
    run_cmd([
        "keytool", "-exportcert", "-storetype", "PKCS12",
        "-keystore", str(path), "-alias", "convoy-beta",
        "-storepass", password, "-file", str(der),
    ])
    return hashlib.sha256(der.read_bytes()).hexdigest()


def make_transport_cert(key_path: Path, pem_path: Path, *, days: int = 30):
    run_cmd([
        "openssl", "req", "-x509", "-newkey", "rsa:3072", "-sha256", "-nodes",
        "-days", str(days), "-subj", "/CN=Convoy Lean Fixture Transport",
        "-keyout", str(key_path), "-out", str(pem_path),
    ])
    der = subprocess.check_output(["openssl", "x509", "-in", str(pem_path), "-outform", "DER"])
    combined = (key_path.read_text() + "\n" + pem_path.read_text()).strip()
    return hashlib.sha256(der).hexdigest(), combined


def wrap_sites_token(pub_pem: Path, token: str) -> str:
    proc = subprocess.run(
        [
            "openssl", "pkeyutl", "-encrypt", "-certin", "-inkey", str(pub_pem),
            "-pkeyopt", "rsa_padding_mode:oaep", "-pkeyopt", "rsa_oaep_md:sha256",
        ],
        input=token.encode("utf-8"),
        capture_output=True,
        check=True,
    )
    return base64.b64encode(proc.stdout).decode("ascii")


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    keys_dir = root / "keys"
    keys_dir.mkdir()

    ci_p12 = keys_dir / "ci.p12"
    owner_p12 = keys_dir / "owner.p12"
    rogue_p12 = keys_dir / "rogue.p12"
    ci_cert_sha = make_pkcs12(ci_p12, "convoy-ci")
    owner_cert_sha = make_pkcs12(owner_p12, "convoy-owner")
    rogue_cert_sha = make_pkcs12(rogue_p12, "convoy-rogue")
    owner_p12_b64 = base64.b64encode(owner_p12.read_bytes()).decode("ascii")
    rogue_p12_b64 = base64.b64encode(rogue_p12.read_bytes()).decode("ascii")

    trans_key = keys_dir / "transport.key"
    trans_pub = keys_dir / "transport.pem"
    trans_sha, trans_secret_pem = make_transport_cert(trans_key, trans_pub, days=30)

    # Create an already-expired X.509 certificate via faketime/openssl ca or enddate manipulation using openssl x509 -days 0 checkend test.
    short_key = keys_dir / "short.key"
    short_pub = keys_dir / "short.pem"
    short_sha, _ = make_transport_cert(short_key, short_pub, days=1)

    # Build realistic baseline +41, baseline +42 (owner-signed), candidate +43 & +44 (CI-signed), plus bad APKs.
    apks_dir = root / "apks"
    apks_dir.mkdir()
    apk41_signed = build_synthetic_apk(apks_dir, "Convoy-Outdoor-Beta-41.apk", 41, owner_p12, "fixturepass")
    apk42_signed = build_synthetic_apk(apks_dir, "Convoy-Outdoor-Beta-42.apk", 42, owner_p12, "fixturepass")
    apk43_ci = build_synthetic_apk(apks_dir, "app-release-43.apk", 43, ci_p12, "fixturepass")
    apk44_ci = build_synthetic_apk(apks_dir, "app-release-44.apk", 44, ci_p12, "fixturepass")
    apk43_debuggable = build_synthetic_apk(apks_dir, "debuggable-43.apk", 43, ci_p12, "fixturepass", debuggable=True)
    apk43_already_owner = build_synthetic_apk(apks_dir, "owner-43.apk", 43, owner_p12, "fixturepass")

    sha41 = hashlib.sha256(apk41_signed.read_bytes()).hexdigest()
    sha42 = hashlib.sha256(apk42_signed.read_bytes()).hexdigest()
    bytes42 = apk42_signed.stat().st_size
    sha43_ci = hashlib.sha256(apk43_ci.read_bytes()).hexdigest()
    payload43 = run_cmd([sys.executable, str(PAYLOAD_TOOL), str(apk43_ci)]).stdout.strip()
    sha44_ci = hashlib.sha256(apk44_ci.read_bytes()).hexdigest()
    payload44 = run_cmd([sys.executable, str(PAYLOAD_TOOL), str(apk44_ci)]).stdout.strip()

    # Mock gh CLI backed by a JSON state file.
    mock_bin = root / "bin"
    mock_bin.mkdir()
    state_path = root / "gh_state.json"
    gh_mock = mock_bin / "gh"
    gh_mock.write_text(
        "#!/usr/bin/env python3\n"
        "import json, os, shutil, sys\n"
        "from pathlib import Path\n"
        "state = json.loads(Path(os.environ['MOCK_GH_STATE']).read_text())\n"
        "args = sys.argv[1:]\n"
        "if args[0] == 'api':\n"
        "    endpoint = [a for a in args[1:] if not a.startswith('-') and a != 'GET'][-1]\n"
        "    if endpoint not in state['api']:\n"
        "        sys.exit(1)\n"
        "    val = state['api'][endpoint]\n"
        "    sys.stdout.write(val if isinstance(val, str) else json.dumps(val))\n"
        "    sys.exit(0)\n"
        "if args[0] == 'run' and args[1] == 'download':\n"
        "    run_id = args[2]\n"
        "    name = args[args.index('--name') + 1]\n"
        "    dest = Path(args[args.index('--dir') + 1])\n"
        "    src = Path(state['artifacts'][f'{run_id}:{name}'])\n"
        "    dest.mkdir(parents=True, exist_ok=True)\n"
        "    for item in src.iterdir():\n"
        "        shutil.copy2(item, dest / item.name)\n"
        "    sys.exit(0)\n"
        "sys.exit(2)\n"
    )
    gh_mock.chmod(0o755)

    base_env = dict(
        os.environ,
        PATH=f"{mock_bin}:{os.environ['PATH']}",
        MOCK_GH_STATE=str(state_path),
        ANDROID_BUILD_TOOLS=str(bt),
        CONVOY_FIXTURE_OWNER_CERT=owner_cert_sha,
        CONVOY_FIXTURE_TRANSPORT_CERT=trans_sha,
        CONVOY_TRANSPORT_CERT_PEM=str(trans_pub),
        CONVOY_SITES_LEASE_BUDGET="1",
        GITHUB_REPOSITORY=REPOSITORY,
        GITHUB_REF_NAME=BRANCH,
    )

    # Verify GITHUB_ACTIONS=true hard-locks production constants and rejects fixture overrides.
    source43 = "43" * 20
    source44 = "44" * 20
    cand_req_43 = root / "cand43.json"
    cand_req_43.write_text(json.dumps({
        "schema": "convoy-lean-candidate-v1",
        "version_code": 43,
        "version_name": "0.7.7-outdoor",
        "package": "com.example.convoy_mesh.outdoor",
        "source_sha": source43,
        "profile": "private-p9-cloud-off",
        "cloud_mode": "cloud-off",
        "transport_recipient_sha256": trans_sha,
        "gradle_cache_id": None,
        "gradle_wrapper_cache_id": None,
    }))
    ci_locked_env = dict(base_env, GITHUB_ACTIONS="true")
    assert run_cmd(["bash", str(LEAN_SCRIPT), "preflight-candidate", str(cand_req_43)], env=ci_locked_env, check=False).returncode != 0
    print("PASS GITHUB_ACTIONS=true hard-locks pinned production certificate fingerprints")

    # Verify transport X.509 expiry preflight rejects certificates expiring within threshold.
    short_req = root / "cand_short.json"
    short_req.write_text(json.dumps(json.loads(cand_req_43.read_text()) | {"transport_recipient_sha256": short_sha}))
    short_env = dict(
        base_env,
        CONVOY_FIXTURE_TRANSPORT_CERT=short_sha,
        CONVOY_TRANSPORT_CERT_PEM=str(short_pub),
    )
    # 1-day cert passes 1-hour check but fails if we test checkend >24h or expired cert.
    expired_key = keys_dir / "expired.key"
    expired_pub = keys_dir / "expired.pem"
    # Generate self-signed cert with negative/zero remaining validity via openssl x509 -days 0:
    run_cmd([
        "openssl", "req", "-x509", "-newkey", "rsa:2048", "-sha256", "-nodes",
        "-days", "1", "-subj", "/CN=ShortCert",
        "-keyout", str(expired_key), "-out", str(expired_pub),
    ])
    # 1-day cert has <=86400s remaining right after creation (~86399s), so -checkend 86400 MUST fail closed!
    exp_der = subprocess.check_output(["openssl", "x509", "-in", str(expired_pub), "-outform", "DER"])
    exp_sha = hashlib.sha256(exp_der).hexdigest()
    exp_req = root / "cand_exp.json"
    exp_req.write_text(json.dumps(json.loads(cand_req_43.read_text()) | {"transport_recipient_sha256": exp_sha}))
    exp_env = dict(
        base_env,
        CONVOY_FIXTURE_TRANSPORT_CERT=exp_sha,
        CONVOY_TRANSPORT_CERT_PEM=str(expired_pub),
    )
    exp_res = run_cmd(["bash", str(LEAN_SCRIPT), "preflight-candidate", str(exp_req)], env=exp_env, check=False)
    assert exp_res.returncode != 0 and "expires within 86400s" in exp_res.stderr
    print("PASS preflight fails closed when transport X.509 certificate is within 24h expiry window")

    # -----------------------------------------------------------------------
    # 1. PROOF 1: Seal candidate once & sign exact binary WITHOUT rebuild
    # -----------------------------------------------------------------------
    gh_out = root / "cand_preflight.out"
    run_cmd(
        ["bash", str(LEAN_SCRIPT), "preflight-candidate", str(cand_req_43)],
        env=dict(base_env, GITHUB_OUTPUT=str(gh_out)),
    )
    assert "version_code=43\n" in gh_out.read_text() and "shared_outing=true\n" in gh_out.read_text()

    # Negative candidate seal controls: debuggable APK and already-owner-signed APK must fail closed.
    assert run_cmd(
        ["bash", str(LEAN_SCRIPT), "seal-candidate", str(cand_req_43), str(apk43_debuggable), str(root / "bad_seal1")],
        env=base_env, check=False,
    ).returncode != 0
    assert run_cmd(
        ["bash", str(LEAN_SCRIPT), "seal-candidate", str(cand_req_43), str(apk43_already_owner), str(root / "bad_seal2")],
        env=base_env, check=False,
    ).returncode != 0

    sealed_cand_43 = root / "sealed_cand_43"
    run_cmd(
        ["bash", str(LEAN_SCRIPT), "seal-candidate", str(cand_req_43), str(apk43_ci), str(sealed_cand_43)],
        env=dict(base_env, GITHUB_RUN_ID="50001", GITHUB_RUN_ATTEMPT="1"),
    )
    cand_cms_bytes = (sealed_cand_43 / "candidate-release.apk.cms").read_bytes()
    assert not cand_cms_bytes.startswith(b"PK\x03\x04"), "Candidate artifact must be CMS encrypted, never raw ZIP/APK"
    cand_receipt_43 = json.loads((sealed_cand_43 / "candidate-receipt.json").read_text())
    assert cand_receipt_43["stage"] == "candidate_tested" and cand_receipt_43["distributable"] is False
    assert cand_receipt_43["apk_sha256"] == sha43_ci and cand_receipt_43["payload_sha256"] == payload43

    # Deterministic owner CLI generates exact approval line and delivery request without AI.
    approval_43 = run_cmd(
        ["bash", str(LEAN_SCRIPT), "print-approval", str(sealed_cand_43 / "candidate-receipt.json")],
        env=base_env,
    ).stdout.strip()
    assert approval_43 == f"CONVOY-BETA APPROVO +43 private-p9-cloud-off CLOUD OFF {source43} PAYLOAD {payload43}"

    # Seal +42 baseline into local custody git repo (testing bootstrap + >90d artifact fallback!).
    base42_sealed_dir = root / "base42_sealed"
    run_cmd(
        ["bash", str(LEAN_SCRIPT), "seal-baseline", "--apk", str(apk42_signed), "--version", "42", "--out-dir", str(base42_sealed_dir)],
        env=base_env,
    )
    base42_manifest = json.loads((base42_sealed_dir / "baseline-manifest.json").read_text())
    custody_bare = root / "custody.git"
    run_cmd(["git", "init", "--bare", "--quiet", str(custody_bare)])
    run_cmd(["git", "--git-dir", str(custody_bare), "config", "uploadpack.allowReachableSHA1InWant", "true"])
    custody_work = root / "custody_work"
    custody_work.mkdir()
    run_cmd(["git", "init", "--quiet"], cwd=custody_work)
    run_cmd(["git", "config", "user.name", "Test"], cwd=custody_work)
    run_cmd(["git", "config", "user.email", "test@example.com"], cwd=custody_work)
    for item in base42_sealed_dir.iterdir():
        shutil.copy2(item, custody_work / item.name)
    run_cmd(["git", "add", "."], cwd=custody_work)
    run_cmd(["git", "commit", "--quiet", "-m", "Encrypted baseline +42 custody"], cwd=custody_work)
    base42_commit = run_cmd(["git", "rev-parse", "HEAD"], cwd=custody_work).stdout.strip()
    run_cmd(["git", "push", "--quiet", str(custody_bare), "HEAD:refs/heads/custody-beta42"], cwd=custody_work)

    # Build candidate job steps dynamically from actual convoy-beta-candidate.yml so YAML & gate never drift!
    rc_steps = [
        {"name": s["name"], "status": "completed", "conclusion": "success"}
        for s in cand_wf["jobs"]["release-candidate"]["steps"]
        if "name" in s
    ]
    inv_steps = [
        {"name": s["name"], "status": "completed", "conclusion": "success"}
        for s in cand_wf["jobs"]["invite-methodchannel-api35"]["steps"]
        if "name" in s
    ]

    gh_state = {
        "api": {
            f"repos/{REPOSITORY}/issues/comments/9001": {
                "issue_url": f"https://api.github.com/repos/{REPOSITORY}/issues/10",
                "user": {"login": "Arduino89"},
                "performed_via_github_app": None,
                "body": approval_43,
            },
            # Old +42 comment (must be rejected if replayed for +43!)
            f"repos/{REPOSITORY}/issues/comments/7624386115": {
                "issue_url": f"https://api.github.com/repos/{REPOSITORY}/issues/10",
                "user": {"login": "Arduino89"},
                "performed_via_github_app": None,
                "body": f"CM42-P9-PRIVATE-APK APPROVO +42 CLOUD OFF {source43}",
            },
            f"repos/{REPOSITORY}/actions/runs/50001": {
                "id": 50001,
                "run_attempt": 1,
                "head_branch": BRANCH,
                "status": "completed",
                "conclusion": "success",
                "path": ".github/workflows/convoy-beta-candidate.yml",
            },
            f"repos/{REPOSITORY}/actions/runs/50001/attempts/1/jobs": {
                "jobs": [
                    {"name": "release-candidate", "status": "completed", "conclusion": "success", "steps": rc_steps},
                    {"name": "invite-methodchannel-api35", "status": "completed", "conclusion": "success", "steps": inv_steps},
                ]
            },
            f"repos/{REPOSITORY}/actions/runs/50001/artifacts": {
                "artifacts": [
                    {"id": 1, "name": "convoy-beta43-candidate-encrypted", "expired": False, "size_in_bytes": len(cand_cms_bytes)}
                ]
            },
        },
        "artifacts": {
            "50001:convoy-beta43-candidate-encrypted": str(sealed_cand_43),
        },
    }
    state_path.write_text(json.dumps(gh_state))

    deliv_req_sign = root / "deliv_sign_43.json"
    run_cmd([
        "bash", str(LEAN_SCRIPT), "prepare-delivery",
        "--operation", "sign-and-upgrade",
        "--comment", "9001",
        "--candidate-receipt", str(sealed_cand_43 / "candidate-receipt.json"),
        "--base-version", "42",
        "--base-source", "git-ref",
        "--base-sha256", sha42,
        "--base-bytes", str(bytes42),
        "--base-encrypted-commit", base42_commit,
        "--base-ciphertext-sha256", base42_manifest["ciphertext_sha256"],
        "--out", str(deliv_req_sign),
    ], env=base_env)

    # Execute gate-delivery + sign-candidate in an empty workspace WITHOUT Flutter, Gradle, or app source!
    runner_temp_1 = root / "runner_temp_1"
    runner_temp_1.mkdir()
    empty_runner_dir = root / "empty_runner_1"
    empty_runner_dir.mkdir()
    sign_env = dict(
        base_env,
        RUNNER_TEMP=str(runner_temp_1),
        GIT_CONFIG_COUNT="1",
        GIT_CONFIG_KEY_0=f"url.{custody_bare}.insteadOf",
        GIT_CONFIG_VALUE_0="https://github.com/Arduino89/convoy-mesh.git",
        GITHUB_RUN_ID="60001",
        GITHUB_RUN_ATTEMPT="1",
        WIFI23_RECIPIENT_PEM=trans_secret_pem,
        KEYSTORE_BASE64=owner_p12_b64,
        KEYSTORE_PASSWORD="fixturepass",
    )
    run_cmd(["bash", str(LEAN_SCRIPT), "gate-delivery", str(deliv_req_sign)], cwd=empty_runner_dir, env=sign_env)
    preupgrade_43_dir = root / "preupgrade_43_artifact"
    run_cmd(["bash", str(LEAN_SCRIPT), "sign-candidate", str(preupgrade_43_dir)], cwd=empty_runner_dir, env=sign_env)

    pre_receipt_43 = json.loads((preupgrade_43_dir / "signed-preupgrade-receipt.json").read_text())
    assert pre_receipt_43["stage"] == "signed_unvalidated"
    assert pre_receipt_43["distributable"] is False and pre_receipt_43["upgrade_verified"] is False
    assert pre_receipt_43["pre_sign_apk_sha256"] == sha43_ci
    assert pre_receipt_43["payload_sha256"] == payload43
    signed43_sha = pre_receipt_43["apk_sha256"]
    assert signed43_sha != sha43_ci
    print("PASS Proof 1: Candidate recovered from CMS custody and owner-signed without recompilation or Flutter/Gradle")

    # -----------------------------------------------------------------------
    # 2. PROOF 2: ADB error recovery on the SAME signed APK (in-run + upgrade-only)
    # -----------------------------------------------------------------------
    classify_script = next(s for s in deliv_job["steps"] if s.get("id") == "classify_upgrade")["run"].replace(
        "${{ steps.gate.outputs.version_code }}", "43"
    )
    require_script = next(s for s in deliv_job["steps"] if s.get("name") == "Require verified signed upgrade outcome")["run"].replace(
        "${{ steps.gate.outputs.version_code }}", "43"
    )
    for case, expected_rc, should_retry in (
        ("pass", 0, False),
        ("adb-offline", 1, True),
        ("app-assertion", 5, False),
        ("checksum-mismatch", 1, False),
    ):
        with tempfile.TemporaryDirectory() as avd_tmp:
            avd_root = Path(avd_tmp)
            fake_adb = avd_root / "adb"
            fake_adb.write_text('#!/bin/sh\nif [ "$TEST_CASE" = adb-offline ]; then echo "adb: device offline" >&2; exit 1; fi\necho 1\n')
            fake_adb.chmod(0o755)
            tdir = avd_root / "tools"
            tdir.mkdir()
            (tdir / "android_require_root.sh").write_text('test "$TEST_CASE" != adb-offline\n')
            (tdir / "wifi39_api35_probe.sh").write_text("exit 0\n")
            (tdir / "android_wifi23_signed_upgrade.sh").write_text(
                'if [ "$TEST_CASE" = app-assertion ]; then exit 5; fi\n'
                'test "$EXPECTED_CLOUD_OFF:$EXPECTED_SHARED_OUTING" = true:true\n'
                'test "$3:$4" = 42:43\n'
            )
            stage_d = avd_root / "convoy-lean-delivery"
            stage_d.mkdir()
            base_f = stage_d / "Convoy-Outdoor-Beta-42.apk"
            cand_f = stage_d / "Convoy-Outdoor-Beta-43.apk"
            base_f.write_bytes(b"base42")
            cand_f.write_bytes(b"signed43")
            good_sha = hashlib.sha256(b"signed43").hexdigest()
            sha_f = stage_d / "signed-43.sha256"
            sha_f.write_text(f"{'0'*64 if case == 'checksum-mismatch' else good_sha}  {cand_f}\n")
            s_env = dict(
                os.environ,
                PATH=f"{avd_root}:{os.environ['PATH']}",
                RUNNER_TEMP=str(avd_root),
                TEST_CASE=case,
                BASE_APK_PATH=str(base_f),
                SIGNED_APK_PATH=str(cand_f),
                SIGNED_SHA256_FILE=str(sha_f),
                BASE_VERSION="42",
                CANDIDATE_VERSION="43",
                EXPECTED_SHARED_OUTING="true",
                EXPECTED_CLOUD_OFF="true",
            )
            res = run_cmd(["bash", str(UPGRADE_SMOKE)], cwd=avd_root, env=s_env, check=False)
            assert res.returncode == expected_rc, f"{case}: got {res.returncode}"
            assert (avd_root / "convoy-signed-upgrade/adb-lost").exists() == should_retry, case
            if expected_rc != 0:
                c_res = run_cmd(["bash", "-c", classify_script], cwd=avd_root, env=s_env, check=False)
                assert (c_res.returncode == 0) == should_retry, case
            v_env = dict(
                s_env,
                FIRST_OUTCOME="failure" if expected_rc else "success",
                RETRY_OUTCOME="success" if should_retry else "skipped",
            )
            v_res = run_cmd(["bash", "-c", require_script], cwd=avd_root, env=v_env, check=False)
            assert (v_res.returncode == 0) == (expected_rc == 0 or should_retry), case

    # Cross-run upgrade-only resume WITHOUT KEYSTORE_BASE64/KEYSTORE_PASSWORD and WITHOUT Sites lease!
    def record_steps(run, outcome):
        steps = [{"name": step["name"], "status": "completed", "conclusion": "success"}
                 for step in deliv_job["steps"] if "name" in step]
        gh_state["api"][f"repos/{REPOSITORY}/actions/runs/{run}/attempts/1/jobs"] = {
            "jobs": [{"name": "protected-delivery", "status": "completed",
                      "conclusion": outcome, "steps": steps}]}
        return steps

    signed_steps = record_steps(60001, "failure")
    next(s for s in signed_steps if s["name"].startswith("Require signed"))["conclusion"] = "failure"
    record_steps(60002, "success")
    record_steps(70002, "success")
    gh_state["api"][f"repos/{REPOSITORY}/actions/runs/60001"] = {
        "id": 60001,
        "run_attempt": 1,
        "head_branch": BRANCH,
        "status": "completed",
        "conclusion": "failure",
        "path": ".github/workflows/convoy-beta-delivery.yml",
    }
    gh_state["api"][f"repos/{REPOSITORY}/actions/runs/60001/artifacts"] = {
        "artifacts": [
            {
                "id": 2,
                "name": "convoy-beta43-signed-preupgrade-encrypted",
                "expired": False,
                "size_in_bytes": (preupgrade_43_dir / "Convoy-Outdoor-Beta-43.apk.cms").stat().st_size,
            }
        ]
    }
    gh_state["artifacts"]["60001:convoy-beta43-signed-preupgrade-encrypted"] = str(preupgrade_43_dir)
    state_path.write_text(json.dumps(gh_state))

    deliv_req_up_only = root / "deliv_upgrade_only_43.json"
    run_cmd([
        "bash", str(LEAN_SCRIPT), "prepare-delivery",
        "--operation", "upgrade-only",
        "--comment", "9001",
        "--version", "43",
        "--profile", "private-p9-cloud-off",
        "--source", source43,
        "--payload-sha256", payload43,
        "--signed-apk-sha256", signed43_sha,
        "--signed-preupgrade-run", "60001",
        "--signed-preupgrade-attempt", "1",
        "--base-version", "42",
        "--base-source", "git-ref",
        "--base-sha256", sha42,
        "--base-bytes", str(bytes42),
        "--base-encrypted-commit", base42_commit,
        "--base-ciphertext-sha256", base42_manifest["ciphertext_sha256"],
        "--out", str(deliv_req_up_only),
    ], env=base_env)

    runner_temp_2 = root / "runner_temp_2"
    runner_temp_2.mkdir()
    up_work_dir = root / "up_work_2"
    up_work_dir.mkdir()
    # Notice: NO KEYSTORE_BASE64 and NO KEYSTORE_PASSWORD in upgrade_only_env!
    upgrade_only_env = dict(
        base_env,
        RUNNER_TEMP=str(runner_temp_2),
        GIT_CONFIG_COUNT="1",
        GIT_CONFIG_KEY_0=f"url.{custody_bare}.insteadOf",
        GIT_CONFIG_VALUE_0="https://github.com/Arduino89/convoy-mesh.git",
        GITHUB_RUN_ID="60002",
        GITHUB_RUN_ATTEMPT="1",
        WIFI23_RECIPIENT_PEM=trans_secret_pem,
    )
    sign_step = next(s for s in signed_steps if s["name"].startswith("Sign exact"))
    sign_step["conclusion"] = "failure"
    state_path.write_text(json.dumps(gh_state))
    rejected = run_cmd(["bash", str(LEAN_SCRIPT), "gate-delivery", str(deliv_req_up_only)],
                       env=upgrade_only_env, check=False)
    assert rejected.returncode and "Missing successful signed evidence" in rejected.stderr
    sign_step["conclusion"] = "success"
    state_path.write_text(json.dumps(gh_state))
    run_cmd(["bash", str(LEAN_SCRIPT), "gate-delivery", str(deliv_req_up_only)], cwd=up_work_dir, env=upgrade_only_env)
    run_cmd(["bash", str(LEAN_SCRIPT), "prepare-upgrade-inputs"], cwd=up_work_dir, env=upgrade_only_env)

    # Seed realistic upgrade smoke evidence and finalize validated distributable custody.
    for sub in ("evidence", "emulator-artifacts", "probe-evidence"):
        (up_work_dir / sub).mkdir()
    (up_work_dir / "evidence/result.txt").write_text("PASS: signed +42 to signed +43 in-place\n")
    (up_work_dir / "evidence/wifi-position-flag.txt").write_text("GPS_POSITION_FLAG=true\n")
    (up_work_dir / "emulator-artifacts/shared-outing.txt").write_text("PASS: P9 Release shows both Outdoor modes\n")
    (up_work_dir / "evidence/downgrade.txt").write_text("Failure [INSTALL_FAILED_VERSION_DOWNGRADE]\n")
    (up_work_dir / "evidence/private-diagnostics.txt").write_text("PRIVATE_DIAGNOSTICS=cloud_off_local_consent_preserved_egress_denied\n")
    (up_work_dir / "probe-evidence/egress.txt").write_text(
        "".join(
            f"API35 phase={ph} endpoint={ep} app_uid=10209 connection_status={int(ph != 'reachable')}\n"
            for ph in ("reachable", "blocked-before", "blocked-after")
            for ep in ("127.0.0.1", "::1")
        )
    )
    validated_43_dir = root / "validated_43_artifact"
    proof = up_work_dir / "probe-evidence/egress.txt"
    original = proof.read_text()
    proof.write_text(original.replace("connection_status=1", "connection_status=0", 1))
    failed = run_cmd(["bash", str(LEAN_SCRIPT), "finalize-validated", str(validated_43_dir)],
                     cwd=up_work_dir, env=upgrade_only_env, check=False)
    assert failed.returncode and "Missing egress proof" in failed.stderr
    proof.write_text(original)
    run_cmd(["bash", str(LEAN_SCRIPT), "finalize-validated", str(validated_43_dir)], cwd=up_work_dir, env=upgrade_only_env)
    val_receipt_43 = json.loads((validated_43_dir / "signed-43-receipt.json").read_text())
    assert val_receipt_43["stage"] == "validated_distributable"
    assert val_receipt_43["distributable"] is True and val_receipt_43["upgrade_verified"] is True
    assert val_receipt_43["apk_sha256"] == signed43_sha
    assert val_receipt_43["signing_run"] == "60001" and val_receipt_43["upgrade_run"] == "60002"
    print("PASS Proof 2: ADB recovery retries only transport loss, and upgrade-only resumes on exact signed APK without keystore or Sites")

    # -----------------------------------------------------------------------
    # 3. PROOF 5 & PROOF 3: Zero promotion before gates + Sites outage & retry
    # -----------------------------------------------------------------------
    # Register run 60002 (validated) in mock gh state.
    gh_state["api"][f"repos/{REPOSITORY}/actions/runs/60002"] = {
        "id": 60002,
        "run_attempt": 1,
        "head_branch": BRANCH,
        "status": "completed",
        "conclusion": "success",
        "path": ".github/workflows/convoy-beta-delivery.yml",
    }
    gh_state["api"][f"repos/{REPOSITORY}/actions/runs/60002/artifacts"] = {
        "artifacts": [
            {
                "id": 3,
                "name": "convoy-beta43-validated-encrypted",
                "expired": False,
                "size_in_bytes": (validated_43_dir / "Convoy-Outdoor-Beta-43.apk.cms").stat().st_size,
            }
        ]
    }
    gh_state["artifacts"]["60002:convoy-beta43-validated-encrypted"] = str(validated_43_dir)

    # Seed realistic Sites bare Git repository in exact post-+42 state (with /beta41/ rollback already present!).
    site_bare = root / "site.git"
    run_cmd(["git", "init", "--bare", "--quiet", "--initial-branch=main", str(site_bare)])
    site_seed = root / "site_seed"
    site_seed.mkdir()
    run_cmd(["git", "init", "--quiet", "--initial-branch=main"], cwd=site_seed)
    run_cmd(["git", "config", "user.name", "Seed"], cwd=site_seed)
    run_cmd(["git", "config", "user.email", "seed@example.com"], cwd=site_seed)
    (site_seed / ".openai").mkdir()
    (site_seed / ".openai/hosting.json").write_text(json.dumps({
        "project_id": "appgprj_6b0475c8e9348191bd3b3a0715880f9c",
        "static": {"directory": "dist"},
    }))
    p41_dir = site_seed / "dist/beta41-47943909107-1"
    p42_dir = site_seed / "dist/beta42-48950604006-2"
    b41_page_dir = site_seed / "dist/beta41"
    for d in (p41_dir, p42_dir, b41_page_dir):
        d.mkdir(parents=True)
    (p41_dir / "part-00").write_bytes(apk41_signed.read_bytes())
    (p42_dir / "part-00").write_bytes(apk42_signed.read_bytes())
    (b41_page_dir / "receipt.json").write_text(json.dumps({"apk_sha256": sha41, "version_code": 41}))
    (b41_page_dir / "index.html").write_text(f"<main>Convoy +41 {sha41}</main>")
    (site_seed / "dist/receipt.json").write_text(json.dumps({
        "apk_sha256": sha42,
        "apk_bytes": bytes42,
        "version_code": 42,
        "package": "com.example.convoy_mesh.outdoor",
        "certificate_sha256": owner_cert_sha,
    }))
    (site_seed / "dist/index.html").write_text(
        f"<main>Convoy +42 aggiornamento dalla +41 60,4 MB {sha42}\n"
        '<a href="/download/Convoy-Outdoor-Beta-42.apk">Scarica</a>\n'
        '<p><a href="/beta41/index.html">Versione di riferimento +41</a></p>\n</main>\n'
        '<script src="download.js?v=42"></script>\n'
    )
    (site_seed / "dist/download.js").write_text(
        f"const expectedSize = {bytes42};\n"
        f"const expectedDigest = '{sha42}';\n"
        "const partUrl = (i) => fetch('beta42-48950604006-2/part-' + i);\n"
        "const name = 'Convoy-Outdoor-Beta-42.apk';\n"
        "navigator.serviceWorker.register('/apk-download-worker.js?v=42');\n"
        "if (navigator.serviceWorker.controller?.scriptURL === new URL('/apk-download-worker.js?v=42', location.href).href && true) {}\n"
    )
    (site_seed / "dist/apk-download-worker.js").write_text(
        'const parts = [{"path":"beta42-48950604006-2/part-00","size":1,"sha":"0"}];\n'
        'const filename = "Convoy-Outdoor-Beta-42.apk";\n'
        "const prefix = '/download/';\n"
    )
    run_cmd(["git", "add", "."], cwd=site_seed)
    run_cmd(["git", "commit", "--quiet", "-m", "Seed live +42 with +41 rollback"], cwd=site_seed)
    site_head_before = run_cmd(["git", "rev-parse", "HEAD"], cwd=site_seed).stdout.strip()
    run_cmd(["git", "push", "--quiet", str(site_bare), "HEAD:refs/heads/main"], cwd=site_seed)

    deliv_req_sites_43 = root / "deliv_sites_43.json"
    run_cmd([
        "bash", str(LEAN_SCRIPT), "prepare-delivery",
        "--operation", "deliver-sites",
        "--comment", "9001",
        "--version", "43",
        "--profile", "private-p9-cloud-off",
        "--source", source43,
        "--payload-sha256", payload43,
        "--signed-apk-sha256", signed43_sha,
        "--validated-run", "60002",
        "--validated-attempt", "1",
        "--base-version", "42",
        "--base-source", "git-ref",
        "--base-sha256", sha42,
        "--base-bytes", str(bytes42),
        "--out", str(deliv_req_sites_43),
    ], env=base_env)

    # Proof 5: Attempt to pass signed_unvalidated (preupgrade) artifact disguised as validated artifact -> MUST FAIL CLOSED!
    bad_unval_dir = root / "bad_unval_as_val"
    bad_unval_dir.mkdir()
    shutil.copy2(preupgrade_43_dir / "Convoy-Outdoor-Beta-43.apk.cms", bad_unval_dir / "Convoy-Outdoor-Beta-43.apk.cms")
    shutil.copy2(preupgrade_43_dir / "signed-preupgrade-receipt.json", bad_unval_dir / "signed-43-receipt.json")
    tampered_state = copy.deepcopy(gh_state)
    tampered_state["artifacts"]["60002:convoy-beta43-validated-encrypted"] = str(bad_unval_dir)
    tampered_state["api"][f"repos/{REPOSITORY}/contents/.github/convoy-beta-sites-lease.json?ref={BRANCH}"] = json.dumps({
        "run": "60003",
        "attempt": "1",
        "source_sha": source43,
        "version_code": 43,
        "wrapped_token": wrap_sites_token(trans_pub, "valid_sites_token_43"),
        "expires_at": int(time.time()) + 900,
    })
    state_path.write_text(json.dumps(tampered_state))
    rt_bad = root / "rt_bad_unval"
    rt_bad.mkdir()
    bad_promo = run_cmd(
        ["bash", str(LEAN_SCRIPT), "gate-delivery", str(deliv_req_sites_43)],
        env=dict(base_env, RUNNER_TEMP=str(rt_bad), GITHUB_RUN_ID="60003", GITHUB_RUN_ATTEMPT="1", CONVOY_SITE_REMOTE=str(site_bare)),
        check=False,
    )
    assert bad_promo.returncode != 0 and "NOT in validated_distributable state" in bad_promo.stderr
    assert run_cmd(["git", "--git-dir", str(site_bare), "rev-parse", "refs/heads/main"]).stdout.strip() == site_head_before
    print("PASS Proof 5: signed_unvalidated (pre-upgrade) APK is categorically refused before Sites promotion")

    # Proof 3a: Sites unavailable (missing/expired lease) fails fast in preflight while preserving validated artifact & live +42!
    state_path.write_text(json.dumps(gh_state))  # No Sites lease present!
    rt_no_lease = root / "rt_no_lease"
    rt_no_lease.mkdir()
    no_lease_res = run_cmd(
        ["bash", str(LEAN_SCRIPT), "gate-delivery", str(deliv_req_sites_43)],
        env=dict(base_env, RUNNER_TEMP=str(rt_no_lease), GITHUB_RUN_ID="60004", GITHUB_RUN_ATTEMPT="1", CONVOY_SITE_REMOTE=str(site_bare)),
        check=False,
    )
    assert no_lease_res.returncode != 0 and "Sites transport lease" in no_lease_res.stderr
    assert (validated_43_dir / "Convoy-Outdoor-Beta-43.apk.cms").is_file()
    assert run_cmd(["git", "--git-dir", str(site_bare), "rev-parse", "refs/heads/main"]).stdout.strip() == site_head_before

    # Simulate interruption after staging but before promoting HTML.
    staged = site_seed / "dist/beta43-60005-1"
    staged.mkdir()
    (staged / "part-00").write_bytes(
        (runner_temp_2 / "convoy-lean-delivery/Convoy-Outdoor-Beta-43.apk").read_bytes())
    run_cmd(["git", "add", "."], cwd=site_seed)
    run_cmd(["git", "commit", "--quiet", "-m", "Interrupted stage"], cwd=site_seed)
    run_cmd(["git", "push", "--quiet", str(site_bare), "HEAD:refs/heads/main"], cwd=site_seed)
    # Proof 3b: Retry ONLY deliver-sites (zero rebuild, zero KEYSTORE, zero emulator!) once fresh lease is supplied.
    gh_state["api"][f"repos/{REPOSITORY}/contents/.github/convoy-beta-sites-lease.json?ref={BRANCH}"] = json.dumps({
        "run": "60005",
        "attempt": "1",
        "source_sha": source43,
        "version_code": 43,
        "wrapped_token": wrap_sites_token(trans_pub, "fresh_sites_bearer_43"),
        "expires_at": int(time.time()) + 900,
    })
    state_path.write_text(json.dumps(gh_state))
    rt_deliver_43 = root / "rt_deliver_43"
    rt_deliver_43.mkdir()
    deliver_43_env = dict(
        base_env,
        RUNNER_TEMP=str(rt_deliver_43),
        GITHUB_RUN_ID="60005",
        GITHUB_RUN_ATTEMPT="1",
        CONVOY_SITE_REMOTE=str(site_bare),
        WIFI23_RECIPIENT_PEM=trans_secret_pem,
    )
    steps = gh_state["api"][f"repos/{REPOSITORY}/actions/runs/60002/attempts/1/jobs"]["jobs"][0]["steps"]
    final = next(s for s in steps if s["name"].startswith("Finalize and seal"))
    final["conclusion"] = "failure"
    state_path.write_text(json.dumps(gh_state))
    rejected = run_cmd(["bash", str(LEAN_SCRIPT), "gate-delivery", str(deliv_req_sites_43)],
                       env=deliver_43_env, check=False)
    assert rejected.returncode and "Missing successful validated evidence" in rejected.stderr
    final["conclusion"] = "success"
    state_path.write_text(json.dumps(gh_state))
    run_cmd(["bash", str(LEAN_SCRIPT), "gate-delivery", str(deliv_req_sites_43)], env=deliver_43_env)
    run_cmd(["bash", str(LEAN_SCRIPT), "deliver-sites"], env=deliver_43_env)

    # A lost response after promotion must not stage again or overwrite rollback.
    replay = run_cmd(["bash", str(LEAN_SCRIPT), "deliver-sites"], env=deliver_43_env)
    assert "already promoted" in replay.stdout
    print("PASS exact private Git promotion replay")

    # Verify private Git source only. Deployment needs independent HTTP evidence.
    inspect_43 = root / "inspect_43"
    run_cmd(["git", "clone", "--quiet", str(site_bare), str(inspect_43)])
    html_43 = (inspect_43 / "dist/index.html").read_text()
    assert html_43.count("Versione di riferimento") == 1
    assert '/beta42/index.html">Versione di riferimento +42<' in html_43
    assert "dalla +42" in html_43 and signed43_sha in html_43
    assert json.loads((inspect_43 / "dist/receipt.json").read_text())["apk_sha256"] == signed43_sha
    assert json.loads((inspect_43 / "dist/beta42/receipt.json").read_text())["apk_sha256"] == sha42
    assert json.loads((inspect_43 / "dist/beta41/receipt.json").read_text())["apk_sha256"] == sha41
    for js_file in (inspect_43 / "dist").rglob("*.js"):
        run_cmd(["node", "--check", str(js_file)])

    # Now test steady-state +43 -> +44 using +43's 90-day validated-encrypted artifact directly (base_source="artifact", ZERO seal-baseline, ZERO Sites lease during sign+upgrade!) AND promote +44 to Sites!
    cand_req_44 = root / "cand44.json"
    cand_req_44.write_text(json.dumps(json.loads(cand_req_43.read_text()) | {"version_code": 44, "source_sha": source44, "profile":"private-p9-eu-330212", "cloud_mode":"p9-eu-330212"}))
    run_cmd(["bash", str(LEAN_SCRIPT), "preflight-candidate", str(cand_req_44)], env=base_env)
    for change in ({"profile":None},{"profile":"private-p9-cloud-off"},{"version_code":43},{"cloud_mode":"cloud-off"}):
        bad = root / "bad-profile.json"
        bad.write_text(json.dumps(json.loads(cand_req_44.read_text()) | change))
        assert run_cmd(["bash", str(LEAN_SCRIPT), "preflight-candidate", str(bad)], env=base_env, check=False).returncode
    sealed_cand_44 = root / "sealed_cand_44"
    run_cmd(
        ["bash", str(LEAN_SCRIPT), "seal-candidate", str(cand_req_44), str(apk44_ci), str(sealed_cand_44)],
        env=dict(base_env, GITHUB_RUN_ID="70001", GITHUB_RUN_ATTEMPT="1"),
    )
    cand_receipt_44 = json.loads((sealed_cand_44 / "candidate-receipt.json").read_text())
    assert cand_receipt_44["cloud_mode"] == "p9-eu-330212" and cand_receipt_44["shared_outing_enabled"]
    approval_44 = run_cmd(["bash", str(LEAN_SCRIPT), "print-approval", str(sealed_cand_44 / "candidate-receipt.json")], env=base_env).stdout.strip()
    gh_state["api"][f"repos/{REPOSITORY}/issues/comments/9002"] = {
        "issue_url": f"https://api.github.com/repos/{REPOSITORY}/issues/10",
        "user": {"login": "Arduino89"},
        "performed_via_github_app": None,
        "body": approval_44,
    }
    gh_state["api"][f"repos/{REPOSITORY}/actions/runs/70001"] = {
        "id": 70001, "run_attempt": 1, "head_branch": BRANCH,
        "status": "completed", "conclusion": "success",
        "path": ".github/workflows/convoy-beta-candidate.yml",
    }
    gh_state["api"][f"repos/{REPOSITORY}/actions/runs/70001/attempts/1/jobs"] = gh_state["api"][f"repos/{REPOSITORY}/actions/runs/50001/attempts/1/jobs"]
    gh_state["api"][f"repos/{REPOSITORY}/actions/runs/70001/artifacts"] = {
        "artifacts": [{"id": 10, "name": "convoy-beta44-candidate-encrypted", "expired": False, "size_in_bytes": 1024}]
    }
    gh_state["artifacts"]["70001:convoy-beta44-candidate-encrypted"] = str(sealed_cand_44)
    # Delete Sites lease completely during +44 sign-and-upgrade to prove 100% independence from Sites!
    del gh_state["api"][f"repos/{REPOSITORY}/contents/.github/convoy-beta-sites-lease.json?ref={BRANCH}"]
    state_path.write_text(json.dumps(gh_state))

    deliv_req_44 = root / "deliv_44.json"
    run_cmd([
        "bash", str(LEAN_SCRIPT), "prepare-delivery",
        "--operation", "sign-and-upgrade",
        "--comment", "9002",
        "--candidate-receipt", str(sealed_cand_44 / "candidate-receipt.json"),
        "--base-version", "43",
        "--base-source", "artifact",
        "--base-sha256", signed43_sha,
        "--base-bytes", str(val_receipt_43["apk_bytes"]),
        "--base-validated-run", "60002",
        "--base-validated-attempt", "1",
        "--out", str(deliv_req_44),
    ], env=base_env)

    rt_44 = root / "rt_44"
    rt_44.mkdir()
    work_44 = root / "work_44"
    work_44.mkdir()
    for sub in ("evidence", "emulator-artifacts", "probe-evidence"):
        (work_44 / sub).mkdir()
    (work_44 / "evidence/result.txt").write_text("PASS: signed +43 to signed +44 in-place\n")
    (work_44 / "evidence/wifi-position-flag.txt").write_text("GPS_POSITION_FLAG=true\n")
    (work_44 / "emulator-artifacts/shared-outing.txt").write_text("PASS: P9 Release\n")
    (work_44 / "evidence/downgrade.txt").write_text("Failure [INSTALL_FAILED_VERSION_DOWNGRADE]\n")
    (work_44 / "evidence/private-diagnostics.txt").write_text("PRIVATE_DIAGNOSTICS=p9_eu_330212_local_consent_preserved_egress_denied\n")
    (work_44 / "probe-evidence/egress.txt").write_text((up_work_dir / "probe-evidence/egress.txt").read_text())
    env_44 = dict(
        base_env,
        RUNNER_TEMP=str(rt_44),
        GITHUB_RUN_ID="70002",
        GITHUB_RUN_ATTEMPT="1",
        WIFI23_RECIPIENT_PEM=trans_secret_pem,
        KEYSTORE_BASE64=owner_p12_b64,
        KEYSTORE_PASSWORD="fixturepass",
    )
    run_cmd(["bash", str(LEAN_SCRIPT), "gate-delivery", str(deliv_req_44)], cwd=work_44, env=env_44)
    run_cmd(["bash", str(LEAN_SCRIPT), "sign-candidate", str(root / "pre44")], cwd=work_44, env=env_44)
    run_cmd(["bash", str(LEAN_SCRIPT), "prepare-upgrade-inputs"], cwd=work_44, env=env_44)
    validated_44_dir = root / "validated_44_artifact"
    run_cmd(["bash", str(LEAN_SCRIPT), "finalize-validated", str(validated_44_dir)], cwd=work_44, env=env_44)
    val_receipt_44 = json.loads((validated_44_dir / "signed-44-receipt.json").read_text())
    assert "CLOUD P9 EU 330212" in approval_44
    assert val_receipt_44["diagnostics_cloud_available"] and not val_receipt_44["legacy_cloud_configured"]
    assert val_receipt_44["cloud_gate_mode"] == "p9-eu-330212"
    signed44_sha = val_receipt_44["apk_sha256"]

    # Promote +44 to Sites as well (+41 -> +42 -> +43 -> +44 multi-generation check!)
    gh_state["api"][f"repos/{REPOSITORY}/actions/runs/70002"] = {
        "id": 70002, "run_attempt": 1, "head_branch": BRANCH,
        "status": "completed", "conclusion": "success",
        "path": ".github/workflows/convoy-beta-delivery.yml",
    }
    gh_state["api"][f"repos/{REPOSITORY}/actions/runs/70002/artifacts"] = {
        "artifacts": [{"id": 11, "name": "convoy-beta44-validated-encrypted", "expired": False, "size_in_bytes": 1024}]
    }
    gh_state["artifacts"]["70002:convoy-beta44-validated-encrypted"] = str(validated_44_dir)
    gh_state["api"][f"repos/{REPOSITORY}/contents/.github/convoy-beta-sites-lease.json?ref={BRANCH}"] = json.dumps({
        "run": "70003", "attempt": "1", "source_sha": source44, "version_code": 44,
        "wrapped_token": wrap_sites_token(trans_pub, "fresh_sites_bearer_44"),
        "expires_at": int(time.time()) + 900,
    })
    state_path.write_text(json.dumps(gh_state))
    deliv_req_sites_44 = root / "deliv_sites_44.json"
    run_cmd([
        "bash", str(LEAN_SCRIPT), "prepare-delivery",
        "--operation", "deliver-sites", "--comment", "9002",
        "--version", "44", "--profile", "private-p9-eu-330212",
        "--source", source44, "--payload-sha256", payload44,
        "--signed-apk-sha256", signed44_sha,
        "--validated-run", "70002", "--validated-attempt", "1",
        "--base-version", "43", "--base-source", "artifact",
        "--base-sha256", signed43_sha, "--base-bytes", str(val_receipt_43["apk_bytes"]),
        "--out", str(deliv_req_sites_44),
    ], env=base_env)
    rt_deliver_44 = root / "rt_deliver_44"
    rt_deliver_44.mkdir()
    env_sites_44 = dict(
        base_env, RUNNER_TEMP=str(rt_deliver_44),
        GITHUB_RUN_ID="70003", GITHUB_RUN_ATTEMPT="1",
        CONVOY_SITE_REMOTE=str(site_bare), WIFI23_RECIPIENT_PEM=trans_secret_pem,
    )
    run_cmd(["bash", str(LEAN_SCRIPT), "gate-delivery", str(deliv_req_sites_44)], env=env_sites_44)
    run_cmd(["bash", str(LEAN_SCRIPT), "deliver-sites"], env=env_sites_44)

    inspect_44 = root / "inspect_44"
    run_cmd(["git", "clone", "--quiet", str(site_bare), str(inspect_44)])
    html_44 = (inspect_44 / "dist/index.html").read_text()
    assert html_44.count("Versione di riferimento") == 1
    assert '/beta43/index.html">Versione di riferimento +43<' in html_44
    assert "dalla +43" in html_44 and signed44_sha in html_44
    assert (inspect_44 / "dist/beta43/receipt.json").is_file()
    assert (inspect_44 / "dist/beta42/receipt.json").is_file()
    assert (inspect_44 / "dist/beta41/receipt.json").is_file()
    for js_file in (inspect_44 / "dist").rglob("*.js"):
        run_cmd(["node", "--check", str(js_file)])
    print("PASS Proof 3: Sites outage preserves validated custody; isolated deliver-sites retry & +41->+42->+43->+44 rollback streams verified")

    # -----------------------------------------------------------------------
    # 4. PROOF 4: Exhaustive negative security, authority, expiry & hash controls
    # -----------------------------------------------------------------------
    base_req_obj = json.loads(deliv_req_44.read_text())

    def expect_gate_reject(label: str, *, req_mut=None, state_mut=None, extra_env=None):
        st = copy.deepcopy(gh_state)
        if state_mut:
            state_mut(st)
        state_path.write_text(json.dumps(st))
        rq = copy.deepcopy(base_req_obj)
        if req_mut:
            req_mut(rq)
        rq_file = root / f"neg_{abs(hash(label))}.json"
        rq_file.write_text(json.dumps(rq))
        rt_neg = root / f"rt_neg_{abs(hash(label))}"
        rt_neg.mkdir(exist_ok=True)
        ev = dict(env_44, RUNNER_TEMP=str(rt_neg))
        if extra_env:
            ev.update(extra_env)
        res = run_cmd(["bash", str(LEAN_SCRIPT), "gate-delivery", str(rq_file)], env=ev, check=False)
        assert res.returncode != 0, f"Negative control unexpectedly passed: {label}"

    expect_gate_reject("combined promotion", req_mut=lambda r: r.update(deliver_sites=True))
    expect_gate_reject("replayed old +42 owner approval comment", req_mut=lambda r: r.update({"owner_approval_comment": "7624386115"}))
    expect_gate_reject("approval comment for +43 reused on +44", req_mut=lambda r: r.update({"owner_approval_comment": "9001"}))
    expect_gate_reject(
        "non-owner GitHub user approval",
        state_mut=lambda s: s["api"][f"repos/{REPOSITORY}/issues/comments/9002"]["user"].update({"login": "intruder"}),
    )
    expect_gate_reject(
        "GitHub App impersonated comment",
        state_mut=lambda s: s["api"][f"repos/{REPOSITORY}/issues/comments/9002"].update({"performed_via_github_app": {"slug": "chatgpt-codex-connector"}}),
    )
    expect_gate_reject("profile mismatch against owner approval", req_mut=lambda r: r.update({"profile": "private-ble-cloud-off"}))
    expect_gate_reject("cloud_mode re-enabling telemetry", req_mut=lambda r: r.update({"cloud_mode": "cloud-on"}))
    expect_gate_reject("owner_authorized false", req_mut=lambda r: r.update({"owner_authorized": False}))
    expect_gate_reject("version_code not greater than base_version_code", req_mut=lambda r: r.update({"base_version_code": 44}))
    expect_gate_reject("tampered candidate_apk_sha256", req_mut=lambda r: r.update({"candidate_apk_sha256": "a" * 64}))
    expect_gate_reject("tampered expected_payload_sha256", req_mut=lambda r: r.update({"expected_payload_sha256": "b" * 64}))
    expect_gate_reject("tampered candidate_ciphertext_sha256", req_mut=lambda r: r.update({"candidate_ciphertext_sha256": "c" * 64}))
    expect_gate_reject(
        "expired candidate artifact",
        state_mut=lambda s: s["api"][f"repos/{REPOSITORY}/actions/runs/70001/artifacts"]["artifacts"][0].update({"expired": True}),
    )
    expect_gate_reject(
        "failed MethodChannel job in candidate run",
        state_mut=lambda s: s["api"][f"repos/{REPOSITORY}/actions/runs/70001/attempts/1/jobs"]["jobs"][1].update({"conclusion": "failure"}),
    )
    expect_gate_reject(
        "expired 90-day baseline artifact without git-ref fallback",
        state_mut=lambda s: s["api"][f"repos/{REPOSITORY}/actions/runs/60002/artifacts"]["artifacts"][0].update({"expired": True}),
    )
    expect_gate_reject("wrong baseline SHA-256", req_mut=lambda r: r.update({"base_apk_sha256": "d" * 64}))
    expect_gate_reject(
        "expired Sites lease on deliver-sites",
        req_mut=lambda r: r.update({
            "operation": "deliver-sites", "validated_run": "70002", "validated_attempt": 1, "signed_apk_sha256": signed44_sha
        }),
        state_mut=lambda s: s["api"].update({
            f"repos/{REPOSITORY}/contents/.github/convoy-beta-sites-lease.json?ref={BRANCH}": json.dumps({
                "run": "70002", "attempt": "1", "source_sha": source44, "version_code": 44,
                "wrapped_token": wrap_sites_token(trans_pub, "expired_tok"),
                "expires_at": int(time.time()) + 30,  # < min_ttl 150s
            })
        }),
    )

    # Also verify rogue owner keystore is rejected during sign-candidate!
    state_path.write_text(json.dumps(gh_state))
    rt_rogue = root / "rt_rogue"
    rt_rogue.mkdir()
    run_cmd(["bash", str(LEAN_SCRIPT), "gate-delivery", str(deliv_req_44)], env=dict(env_44, RUNNER_TEMP=str(rt_rogue)))
    rogue_res = run_cmd(
        ["bash", str(LEAN_SCRIPT), "sign-candidate", str(root / "rogue_out")],
        env=dict(env_44, RUNNER_TEMP=str(rt_rogue), KEYSTORE_BASE64=rogue_p12_b64),
        check=False,
    )
    assert rogue_res.returncode != 0 and "Owner keystore certificate SHA-256 mismatch" in rogue_res.stderr
    print("PASS Proof 4: All negative authority, hash, certificate, baseline expiry, and Sites lease controls fail closed")


# ---------------------------------------------------------------------------
# 5. Git diff vs Lean workflow trigger paths audit (zero-trigger proof)
# ---------------------------------------------------------------------------
changed_lines = run_cmd(["git", "status", "--porcelain"], cwd=REPO).stdout.splitlines()
changed_paths = [line[3:].strip() for line in changed_lines if line.strip()]
for wf_path in sorted((REPO / ".github/workflows").glob("*.yml")):
    wf_doc = yaml.load(wf_path.read_text(), Loader=yaml.BaseLoader)
    on_block = wf_doc.get("on") or {}
    push_block = on_block.get("push") if isinstance(on_block, dict) else None
    if isinstance(push_block, dict):
        branches = push_block.get("branches") or []
        if BRANCH in branches:
            patterns = push_block.get("paths") or []
            for ch in changed_paths:
                for pat in patterns:
                    if pat.endswith("/**"):
                        triggered = ch.startswith(pat[:-2])
                    else:
                        triggered = fnmatch.fnmatch(ch, pat)
                    if triggered and wf_path.name == "android-debug.yml":
                        continue  # ordinary CI, suppressed by [skip ci] on review commits
                    assert not triggered, f"Changed file {ch!r} would trigger workflow {wf_path.name} via pattern {pat!r}!"

print(f"PASS workflow trigger audit: {len(changed_paths)} modified/new paths trigger ZERO protected workflows on push")
