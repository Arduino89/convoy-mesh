"""Public inert pilot only. Never accepts an APK, signing input or destination from a caller."""
import hashlib
import json
import re

REPO = "Arduino89/convoy-mesh"
REPO_ID = 1036940870
OWNER = 152981025
BRANCH = "proposal/lean-pilot-703"
LOCK = "proposal/lean-reservation-703"
ENV = "lean-inert-review-703"
ROLES = ("left", "right")


def check(ok, message):
    if not ok:
        raise ValueError(message)


def encode(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("ascii")


def sha(data):
    return hashlib.sha256(data).hexdigest()


def claim(intent, *, run, attempt, job, actor, ref, role, public):
    """Flat, canonical, scoped to this one exercise. Each process needs its own key."""
    check(type(intent) is str and re.fullmatch("[0-9a-f]{64}", intent), "intent")
    check(all(type(n) is int and n > 0 for n in (run, attempt, job, actor)), "identities")
    check(attempt == 1 and role in ROLES and actor == OWNER and ref == "refs/heads/" + BRANCH,
          "unexpected execution")
    check(type(public) is bytes and len(public) == 32, "public key")
    return encode(dict(schema="convoy-inert-claim-703", repository=REPO_ID, intent=intent, run=run,
                       attempt=attempt, job=job, actor=actor, ref=ref, role=role,
                       slot="refs/heads/" + LOCK, public=public.hex(), operation="sign-inert-once"))


def require_winner(expected, read):
    observed = read()
    check(type(observed) is bytes and observed == expected, "not confirmed reservation owner")


def sign_reserved(key, data, expected, read):
    """Only live holders of the unique winning private key can produce a valid signature."""
    check(key.public_key().public_bytes_raw().hex() == json.loads(expected)["public"], "worker key")
    require_winner(expected, read)
    return key.sign(data)
