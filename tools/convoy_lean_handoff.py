"""Deterministic, read-only Outdoor delivery handoff. No signing or lease issuance."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import time

REPO = "Arduino89/convoy-mesh"
REF = "experiment/wifi-direct-offline-lab-20261121"
PATH = ".github/workflows/convoy-beta-transport.yml"
REQUEST = ".github/convoy-beta-transport-request.json"
SITE = "appgprj_6b0475c8e9348191bd3b3a0715880f9c"
GATE = "Verify signed lineage and validated custody"
WAIT = "Await bound Sites lease"
TRANSFER = "Transfer validated Outdoor release"
HEX = r"[0-9a-f]{64}"
NUM = r"[1-9][0-9]*"


def require(ok, label):
    if not ok:
        raise ValueError("HOLD " + label)


def single(pairs):
    out = dict(pairs)
    require(len(out) == len(pairs), "duplicate field")
    return out


def parse(raw):
    obj = json.loads(raw, object_pairs_hook=single)
    require(type(obj) is dict, "record")
    return obj


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def match(obj, **fields):
    for k, expected in fields.items():
        require(k in obj and type(obj[k]) is type(expected) and obj[k] == expected, k)


def handoff(parent, validated, reviewed):
    # The receipt digest must be supplied from independent review. This
    # comparison is not authentication of the reviewer or authorization.
    require(sha(validated) == reviewed, "reviewed receipt digest")
    s, v = parse(parent), parse(validated)
    match(s, schema="convoy-lean-delivery-v1", package="com.example.convoy_mesh.outdoor",
          version_name="0.7.7-outdoor", profile="private-p9-eu-330212", cloud_mode="p9-eu-330212",
          owner_authorized=True, deliver_sites=False, base_source="artifact",
          validated_run=None, validated_attempt=None, signed_apk_sha256=None,
          signed_preupgrade_run=None, signed_preupgrade_attempt=None,
          base_encrypted_commit=None, base_ciphertext_sha256=None)
    require(s["operation"] in ("sign-and-upgrade", "sign-only"), "original signing request")
    require(type(s["version_code"]) is int and s["version_code"] >= 53, "version")
    match(s, base_version_code=s["version_code"] - 1)
    for k in ("base_apk_bytes", "base_validated_attempt", "candidate_attempt"):
        require(type(s[k]) is int and s[k] > 0, k)
    for k in ("candidate_run", "base_validated_run", "owner_approval_comment"):
        require(re.fullmatch(NUM, s[k]), k)
    require(re.fullmatch(r"[a-f0-9]{40}", s["source_sha"]), "source")
    for k in ("candidate_apk_sha256", "candidate_ciphertext_sha256", "base_apk_sha256",
              "expected_owner_cert_sha256", "expected_payload_sha256", "transport_recipient_sha256"):
        require(re.fullmatch(HEX, s[k]), k)
    match(v, schema="convoy-lean-validated-receipt-v1", stage="validated_distributable",
          distributable=True, upgrade_verified=True, upgrade_api=35, upgrade_egress_denied=True,
          downgrade_rejected=True, wifi_positions_enabled=True, shared_outing_enabled=True,
          diagnostics_cloud_available=True, legacy_cloud_configured=False, build_type="release",
          abis=["arm64-v8a", "armeabi-v7a", "x86_64"], cloud_gate_mode=s["cloud_mode"],
          cloud_gate_comment=s["owner_approval_comment"], certificate_sha256=s["expected_owner_cert_sha256"],
          payload_sha256=s["expected_payload_sha256"], pre_sign_apk_sha256=s["candidate_apk_sha256"],
          recipient_certificate_sha256=s["transport_recipient_sha256"])
    for k in ("profile", "package", "source_sha", "candidate_run", "version_name", "version_code",
              "base_version_code", "base_apk_sha256", "base_source"):
        match(v, **{k: s[k]})
    for k in ("signing_run", "attempt", "upgrade_run", "upgrade_attempt"):
        require(re.fullmatch(NUM, v[k]), k)
    require(type(v["apk_bytes"]) is int and v["apk_bytes"] > 0, "apk bytes")
    for k in ("apk_sha256", "ciphertext_sha256"):
        require(re.fullmatch(HEX, v[k]), k)
    return dict(s, operation="deliver-sites", validated_run=v["upgrade_run"],
                validated_attempt=int(v["upgrade_attempt"]), signed_apk_sha256=v["apk_sha256"],
                signing_request_sha256=sha(parent), validated_receipt_sha256=reviewed,
                site_id=SITE, audience="owner-only", previous="preserve")


def api(path):
    return subprocess.check_output(["gh", "api", "repos/" + REPO + "/" + path], timeout=15)


def readiness(request, run, attempt, head, get=api):
    """Observe a job, not just an in-progress workflow waiting for approval."""
    require(re.fullmatch(NUM, run) and re.fullmatch(NUM, attempt) and
            re.fullmatch("[a-f0-9]{40}", head), "run binding")
    req = parse(request)
    match(req, operation="deliver-sites", site_id=SITE, audience="owner-only", previous="preserve")
    path = "actions/runs/" + run
    r = parse(get(path))
    match(r, id=int(run), run_attempt=int(attempt), head_sha=head, head_branch=REF,
          path=PATH, event="push", conclusion=None)
    match(r["repository"], full_name=REPO)
    if r["status"] in ("queued", "waiting", "pending", "requested"):
        return None
    match(r, status="in_progress")
    jobs = parse(get(f"{path}/attempts/{attempt}/jobs"))
    if jobs.get("total_count") == 0 and jobs.get("jobs") == []:
        return None
    match(jobs, total_count=1)
    job, = jobs["jobs"]
    match(job, name="private-transport", head_sha=head, run_id=int(run), run_attempt=int(attempt),
          conclusion=None)
    if job["status"] in ("waiting", "pending", "queued"):
        return None
    match(job, status="in_progress")
    steps = job["steps"]
    gates = [s for s in steps if s["name"] == GATE]
    if not gates:
        return None
    gate, = gates
    if gate["status"] != "completed":
        return None
    match(gate, conclusion="success")
    running = [s for s in steps if s["status"] == "in_progress"]
    if not running:
        return None
    active, = running
    if active["name"] not in (WAIT, TRANSFER):
        return None
    if active["name"] == TRANSFER:
        wait, = [s for s in steps if s["name"] == WAIT]
        match(wait, status="completed", conclusion="success")
    # Bind to immutable request bytes. A new run or attempt needs fresh inspection.
    import base64
    contents = parse(get(f"contents/{REQUEST}?ref={head}"))
    match(contents, encoding="base64")
    require(base64.b64decode(contents["content"]) == request, "request bytes")
    return dict(action="READY_FOR_LEASE" if active["name"] == WAIT else "TRANSFER_IN_PROGRESS",
                run=run, attempt=attempt, version_code=req["version_code"], source_sha=req["source_sha"],
                receipt=req["validated_receipt_sha256"], site_id=SITE, request_sha256=sha(request))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    cmd = parser.add_subparsers(dest="command", required=True)
    for mode in ("prepare", "verify"):
        sub = cmd.add_parser(mode)
        sub.add_argument("sign_request", type=Path)
        sub.add_argument("validated_receipt", type=Path)
        if mode == "prepare":
            sub.add_argument("--reviewed-sha256", required=True)
        else:
            sub.add_argument("request", type=Path)
    sub = cmd.add_parser("watch")
    sub.add_argument("request", type=Path)
    sub.add_argument("run")
    sub.add_argument("attempt")
    sub.add_argument("head")
    sub.add_argument("--seconds", type=int, default=0)
    args = parser.parse_args()
    if args.command == "watch":
        require(0 <= args.seconds <= 1800, "watch duration")
        deadline = time.monotonic() + args.seconds
        request = args.request.read_bytes()
        while True:
            result = readiness(request, args.run, args.attempt, args.head)
            if result:
                print(json.dumps(result, sort_keys=True))
                return
            if time.monotonic() >= deadline:
                raise SystemExit("HOLD job not ready")
            time.sleep(5)
    source, receipt = args.sign_request.read_bytes(), args.validated_receipt.read_bytes()
    if args.command == "prepare":
        print(json.dumps(handoff(source, receipt, args.reviewed_sha256), sort_keys=True, indent=2))
    else:
        expected = parse(args.request.read_bytes())
        derived = handoff(source, receipt, expected["validated_receipt_sha256"])
        require(json.dumps(derived, sort_keys=True) == json.dumps(expected, sort_keys=True), "handoff")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError) as error:
        raise SystemExit("HOLD invalid or unavailable evidence") from error
