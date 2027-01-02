"""Private LAB2 binding check and single synthetic EU request. No redirects."""
import hashlib
import hmac
import http.client
import json
import os
import re
import sys
import uuid


def validate(token, pin):
    if (not re.fullmatch(r"phc_[A-Za-z0-9_-]{16,200}", token)
            or re.match(r"phc_(synthetic|placeholder|example|dummy|test_|fake_|your_|x{8}|0{8})", token, re.I)):
        raise SystemExit("Missing or invalid ingestion binding")
    if not pin:
        return "Independent digest absent; destination readback mandatory"
    if not re.fullmatch("[0-9a-f]{64}", pin) or not hmac.compare_digest(
            hashlib.sha256(token.encode()).hexdigest(), pin):
        raise SystemExit("Malformed or mismatched EU reference")
    return "Independent digest matched; destination readback mandatory"


def probe(token, connection):
    event = {
        "event": "aware_lab_destination_probe",
        "uuid": str(uuid.uuid4()),
        "properties": {
            "distinct_id": "synthetic-" + uuid.uuid4().hex,
            "synthetic": True,
            "$geoip_disable": True,
            "$process_person_profile": False,
        },
    }
    print("Probe UUID", event["uuid"], "session", event["properties"]["distinct_id"], flush=True)
    try:
        body = json.dumps({"api_key": token, "batch": [event]}).encode()
        connection.request("POST", "/batch/", body, {"Content-Type": "application/json"})
        response = connection.getresponse()
        if response.status != 200:
            raise SystemExit(f"HOLD HTTP {response.status}; no retry")
        data = json.loads(response.read(8192))
        status = data.get("status")
        if not (status == "Ok" or type(status) is int and status == 1):
            raise SystemExit("HOLD ambiguous ACK; no retry")
        quota = data.get("quota_limited", False)
        if quota is not False and quota != []:
            raise SystemExit("HOLD quota or unknown response; no retry")
    except Exception:
        raise SystemExit("HOLD ambiguous transport or response; no retry") from None
    finally:
        connection.close()
    print("HTTP 200 ACK; HOLD until exact EU 330212 readback")


if __name__ == "__main__":
    key = os.environ.get("CONVOY_LAB_POSTHOG_TOKEN", "")
    print(validate(key, os.environ.get("CONVOY_EU_330212_TOKEN_SHA256", "")))
    if sys.argv[1:] == ["--probe"]:
        if (os.getenv("GITHUB_REPOSITORY") != "Arduino89/convoy-mesh"
                or os.getenv("GITHUB_RUN_ATTEMPT") != "1"
                or os.getenv("GITHUB_JOB") != "candidate"
                or os.getenv("GITHUB_REF") != "refs/heads/experiment/wifi-direct-offline-lab-20261121"):
            raise SystemExit("Protected candidate only")
        probe(key, http.client.HTTPSConnection("eu.i.posthog.com", timeout=15))
    elif sys.argv[1:] != ["--check"]:
        raise SystemExit("Expected --check or --probe")
