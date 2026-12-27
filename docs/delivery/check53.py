"""Guard regression. Run from a checkout with the proposed EU pin change."""
from hashlib import sha256
from pathlib import Path
import os, subprocess as sp, tempfile

patch = Path(__file__).with_name("53-pin.patch").resolve()
script = "tools/wifi40_release_build.sh"
with tempfile.TemporaryDirectory() as root:
    app = Path(root) / "ConvoyMeshApp"
    app.mkdir()
    (app / "pubspec.yaml").write_text("version: 0.7.7-outdoor+53\n")
    src = Path(root) / script
    src.parent.mkdir()
    src.write_bytes(Path(script).read_bytes())
    stub = Path(root) / "flutter"
    stub.write_text('#!/bin/sh\ntest -z "${CONVOY_LAB_POSTHOG_TOKEN:-}" && exit 77\nexit 88\n')
    stub.chmod(0o700)
    # No release tools, credentials or network. A synthetic fixture only.
    sample = "phc_" + "Z"*24
    pin = sha256(sample.encode()).hexdigest()
    env = dict(PATH=root+":/usr/bin:/bin", RUNNER_TEMP=root,
               CONVOY_LAB_POSTHOG_TOKEN=sample, EXPECTED_VERSION_CODE="53")
    sp.run(["git","init","-q"], cwd=root, check=True)
    sp.run(["git","-c","user.name=Test","-c","user.email=test@example.invalid",
            "commit","-qm","fixture","--allow-empty","--no-gpg-sign"],cwd=root,check=True)
    env["SOURCE_COMMIT"]=sp.check_output(["git","rev-parse","HEAD"],cwd=root,text=True).strip()
    sp.run(["git","apply","--reverse",patch],cwd=root,check=True)
    for patched in (False,True):
        if patched:
            sp.run(["git","apply",patch],cwd=root,check=True)
        for ref,expected in [(None,1 if patched else 77),("",1 if patched else 77),("bad",1),("0"*64,1),(pin,77)]:
            proc=sp.run(["bash",src,"private-p9-eu-330212"],cwd=app,
                        env=env if ref is None else dict(env,CONVOY_EU_330212_TOKEN_SHA256=ref),
                        capture_output=True)
            if any(v.encode() in proc.stdout + proc.stderr for v in (sample,pin)):
                raise SystemExit("fixture value leaked")
            if proc.returncode!=expected or (expected==1 and b"ingestion reference" not in proc.stderr):
                raise SystemExit("unexpected guard result")
    if src.read_bytes() != Path(script).read_bytes():
        raise SystemExit("fixture did not exercise the proposed checkout")
    print("PASS before/after, missing, empty, malformed, mismatch, match, no disclosure. Flutter stub only.")
