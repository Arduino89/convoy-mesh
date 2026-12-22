"""Public inert pilot only. Never accepts an APK, signing input or destination from a caller."""
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
from urllib.parse import quote

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey

REPO = "Arduino89/convoy-mesh"
REPO_ID = 1036940870
OWNER = 152981025
LOGIN = "Arduino89"
BRANCH = "proposal/lean-pilot-704"
LOCK = "proposal/lean-reservation-704"
ENV = "lean-inert-review-704"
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
    return encode(dict(schema="convoy-inert-claim-704", repository=REPO_ID, intent=intent, run=run,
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


# Everything below this line is for the isolated pilot, never the beta workflows.
FLOW = ".github/workflows/lean-pilot.yml"
DATA = b"CONVOY-INERT-704\nno-apk-no-release\n"
ROOT = "repos/" + REPO + "/"
LABEL = "inert-custody-704"


def get(path):
    raw = subprocess.check_output(["gh", "api", "--hostname", "github.com", "-H",
                                   "X-GitHub-Api-Version: 2026-03-10", ROOT + path], timeout=20)
    return json.loads(raw)


def user(person):
    check((person["type"], person["login"], person["id"]) ==
          ("User", LOGIN, OWNER), "actor")


def evidence(run, head, *, approved, read=get, now=None):
    """The reviewer and eligibility come from GitHub, never a workflow input."""
    check(type(run) is int and run > 0 and re.fullmatch("[0-9a-f]{40}", head), "source")
    path = f"actions/runs/{run}"
    r = read(path)
    for key in ("repository", "head_repository"):
        check((r[key]["id"], r[key]["full_name"]) == (REPO_ID, REPO), key)
    for key in ("actor", "triggering_actor"):
        user(r[key])
    check((r["id"], r["run_attempt"], r["head_sha"], r["head_branch"], r["path"], r["event"])
          == (run, 1, head, BRANCH, FLOW, "push"), "execution")
    env = read("environments/" + ENV)
    check(env["name"] == ENV and env["can_admins_bypass"] is False, "environment")
    rules = env["protection_rules"]
    check(sorted(r["type"] for r in rules) in
          (["required_reviewers"], ["branch_policy", "required_reviewers"]), "environment protections")
    review, = [rule for rule in rules if rule["type"] == "required_reviewers"]
    reviewer, = review["reviewers"]
    check(reviewer["type"] == "User" and review["prevent_self_review"] is False, "review policy")
    user(reviewer["reviewer"])
    check(env["deployment_branch_policy"] ==
          dict(protected_branches=False, custom_branch_policies=True), "branch policy")
    branches = read("environments/" + ENV + "/deployment-branch-policies")
    branch, = branches["branch_policies"]
    check(branches["total_count"] == 1 and branch["type"] == "branch" and
          branch["name"] == BRANCH, "deployment branch")
    expires = int(datetime.fromisoformat(r["created_at"].replace("Z", "+00:00")).timestamp()) + 86400
    policies = []
    for name in (BRANCH, LOCK):
        effective = read("rules/branches/" + quote(name, safe=""))
        by_type = {row["type"]: row["ruleset_id"] for row in effective}
        check(len(effective) == 3 and set(by_type) == {"creation", "update", "deletion"}
              and by_type["update"] == by_type["deletion"] != by_type["creation"]
              and all(r["ruleset_source_type"] == "Repository" and r["ruleset_source"] == REPO
                      for r in effective), "unprotected scope")
        policies.append(by_type)
    check(policies[0] == policies[1], "inconsistent protections")
    manifest = dict(policy_ids=policies[0], schema="pilot-704-v1", repository=REPO_ID, actor=OWNER, ref="refs/heads/" + BRANCH,
                    head=head, workflow=r["workflow_id"], path=FLOW, run=run, attempt=1,
                    environment=env["id"], reviewer=OWNER, operation="sign-inert-once",
                    slot="refs/heads/" + LOCK, roles=list(ROLES), version=704,
                    payload=sha(DATA), custody=LABEL, expires=expires)
    intent = sha(encode(manifest))
    if approved:
        entry, = read(path + "/approvals")
        target, = entry["environments"]
        user(entry["user"])
        check(target["id"] == env["id"] and target["name"] == ENV
              and entry["state"] == "approved", "native review")
        check(entry["comment"] != "", "empty review comment")
        check(entry["comment"] == intent, "review digest mismatch")
    if now is not None:
        check(expires - 86400 <= now < expires and r["status"] == "in_progress", "not live")
    return manifest, intent


def job_for(run, role, read=get):
    check(role in ROLES, "unexpected role")
    page = read(f"actions/runs/{run}/attempts/1/jobs?per_page=100")
    check(page["total_count"] == len(page["jobs"]), "job pagination")
    job, = [j for j in page["jobs"] if j["name"] == "claim-" + role]
    check(job["run_id"] == run and job["run_attempt"] == 1 and job["runner_id"] > 0, "job")
    return job


def proposal(manifest, role, public, read=get):
    job = job_for(manifest["run"], role, read)
    check(job["head_sha"] == manifest["head"], "job source")
    return claim(sha(encode(manifest)), run=manifest["run"], attempt=manifest["attempt"],
                 actor=manifest["actor"], ref=manifest["ref"], job=job["id"], role=role, public=public)


def lookup(manifest, read=get):
    refs = read("git/matching-refs/heads/" + LOCK)
    if refs == []:
        return None
    ref, = refs
    check(ref["ref"] == manifest["slot"] and ref["object"]["type"] == "commit", "slot")
    commit = read("git/commits/" + ref["object"]["sha"])
    parent, = commit["parents"]
    check(parent["sha"] == manifest["head"] and commit["sha"] == ref["object"]["sha"], "slot ancestry")
    source = read("git/commits/" + manifest["head"])
    check(source["sha"] == manifest["head"] and not source["parents"]
          and commit["tree"]["sha"] == source["tree"]["sha"], "different reservation tree")
    return commit["message"].encode()


def verify_receipt(manifest, raw, read=get):
    record = json.loads(raw)
    check(set(record) == {"claim", "signature", "data"} and encode(record) == raw, "receipt schema")
    c = record["claim"]
    public = bytes.fromhex(c["public"])
    owner = proposal(manifest, c["role"], public, read)
    check(encode(c) == owner and record["data"] == DATA.decode(), "receipt binding")
    require_winner(owner, lambda: lookup(manifest, read))
    Ed25519PublicKey.from_public_bytes(public).verify(bytes.fromhex(record["signature"]), owner + DATA)
    return sha(raw)


def runner(mode, read=get):
    e = os.environ
    head = e["GITHUB_SHA"]
    run = int(e["GITHUB_RUN_ID"])
    event = json.loads(Path(e["GITHUB_EVENT_PATH"]).read_bytes())
    check(event["created"] is True and event["deleted"] is False and event["forced"] is False and
          event["after"] == head and event["repository"]["id"] == REPO_ID, "push")
    user(event["sender"])
    check(e["GITHUB_RUN_ATTEMPT"] == "1" and e["GITHUB_REF"] == "refs/heads/" + BRANCH and
          e["GITHUB_WORKFLOW_REF"] == f"{REPO}/{FLOW}@refs/heads/{BRANCH}" and
          e["GITHUB_WORKFLOW_SHA"] == head and e["GITHUB_REPOSITORY"] == REPO and
          e["GITHUB_EVENT_NAME"] == "push", "workflow")
    check(subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() == head, "checkout")
    manifest, intent = evidence(run, head, approved=mode != "preview", read=read, now=time.time())
    if mode == "preview":
        check(lookup(manifest, read) is None, "occupied slot")
        with open(e["GITHUB_STEP_SUMMARY"], "a") as out:
            print("### Prova inerte 704 · Una firma sintetica, nessun APK o pubblicazione",
                  "In **Review deployments** seleziona solo `lean-inert-review-704`. "
                  "Incolla nel commento i 64 caratteri qui sotto. Verifica il testo prima di approvare. "
                  "Se il campo manca o resta vuoto, chiudi senza approvare.",
                  "```\n" + intent + "\n```", "Intento verificabile", "```json\n" + encode(manifest).decode() + "\n```",
                  sep="\n\n", file=out)
        with open(e["GITHUB_OUTPUT"], "a") as out:
            print("intent=" + intent, file=out)
        return
    check(e["INTENT"] == intent, "preview changed")
    if mode == "gate":
        check(lookup(manifest, read) is None, "occupied slot")
        return
    if mode == "verify":
        raw = Path("receipt.json").read_bytes()
        print("INERT_CUSTODY_VERIFIED", intent, verify_receipt(manifest, raw, read))
        return
    role = e["ROLE"]
    check(role in ROLES, "role")
    root = Path(e["RUNNER_TEMP"])
    secret = root / "pilot-704-private"
    if mode == "offer":
        check(lookup(manifest, read) is None, "late worker")
        key = Ed25519PrivateKey.generate()
        public = key.public_key().public_bytes_raw()
        with os.fdopen(os.open(secret, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600), "wb") as f:
            f.write(key.private_bytes_raw())
        Path("offer.json").write_bytes(proposal(manifest, role, public, read))
        with open(e["GITHUB_OUTPUT"], "a") as out:
            print("public=" + public.hex(), file=out)
        return
    check(mode == "consume", "command")
    key = Ed25519PrivateKey.from_private_bytes(secret.read_bytes())
    secret.unlink()
    owner = proposal(manifest, role, key.public_key().public_bytes_raw(), read)
    check(Path("offer.json").read_bytes() == owner, "offer")
    for _ in range(60):
        observed = lookup(manifest, read)
        if observed is not None:
            break
        time.sleep(5)
    check(observed is not None, "no reservation")
    won = owner == observed
    if not won:
        other = json.loads(observed)
        check(other["role"] != role and observed == proposal(manifest, other["role"],
              bytes.fromhex(other["public"]), read), "unknown reservation")
    if won:
        check(evidence(run, head, approved=True, read=read, now=time.time())[1] == intent, "decision drift")
        with (root / "pilot-704-spent").open("xb") as spent:
            spent.write(owner)
        signature = sign_reserved(key, owner + DATA, owner, lambda: lookup(manifest, read))
        receipt = encode(dict(claim=json.loads(owner), signature=signature.hex(), data=DATA.decode()))
        print("INERT_VERIFIED", verify_receipt(manifest, receipt, read))
        with Path("receipt.json").open("xb") as f:
            f.write(receipt)
    with open(e["GITHUB_OUTPUT"], "a") as out:
        print("won=" + str(won).lower(), file=out)


if __name__ == "__main__":
    runner(sys.argv[1])
