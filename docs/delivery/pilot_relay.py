"""Operator side of 704. No activation by default. Never approves a deployment."""
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from zipfile import ZipFile
import argparse
import json
from pathlib import Path
import re
import subprocess
import time

import inert_pilot as pilot
from inert_pilot import check
import setup_inert_704 as admin

HERE = Path(__file__).resolve().parent


def git(*args, data=b""):
    return subprocess.check_output(["git", *args], input=data, timeout=15).decode().strip()


def build():
    """Deterministic local orphan. Only the two reviewed files, no inherited workflows."""
    def obj(kind, raw):
        return git("hash-object", "-t", kind, "-w", "--stdin", data=raw)

    def tree(*entries):
        return git("mktree", data="".join(entries).encode())

    script = obj("blob", (HERE / "inert_pilot.py").read_bytes())
    flow = obj("blob", (HERE / "lean-pilot.yml.example").read_bytes())
    workflows = tree(f"100644 blob {flow}\tlean-pilot.yml\n")
    github = tree(f"040000 tree {workflows}\tworkflows\n")
    root = tree(f"040000 tree {github}\t.github\n", f"100644 blob {script}\tinert_pilot.py\n")
    who = "Codex <noreply@github.com> 1797948000 +0000"
    commit = obj("commit", (f"tree {root}\nauthor {who}\ncommitter {who}\n\n"
                            "Inert 704: one GitHub review, synthetic bytes only\n").encode())
    return commit, root


def offers(manifest, read):
    run = manifest["run"]
    page = read(f"actions/runs/{run}/artifacts?per_page=100")
    check(page["total_count"] == len(page["artifacts"]) <= 2, "unexpected artifact set")
    if len(page["artifacts"]) < 2:
        return None
    claims, runners = [], set()
    for role in pilot.ROLES:
        artifact, = [a for a in page["artifacts"] if a["name"].startswith(f"offer-{role}-")]
        public = artifact["name"].removeprefix(f"offer-{role}-")
        check(re.fullmatch("[0-9a-f]{64}", public) and artifact["expired"] is False
              and artifact["size_in_bytes"] > 0 and artifact["workflow_run"]["id"] == run
              and artifact["workflow_run"]["head_sha"] == manifest["head"], "offer")
        job = pilot.job_for(run, role, read)
        check(job["status"] == "in_progress", "worker not live")
        runners.add(job["runner_id"])
        if not any(s["name"] == "Publish public offer" and s["conclusion"] == "success"
                   for s in job["steps"]):
            return None
        claims.append(pilot.proposal(manifest, role, bytes.fromhex(public), read))
    check(len(runners) == 2 and len({json.loads(x)["public"] for x in claims}) == 2,
          "distinct workers required")
    return claims


def post(path, body):
    check(path in ("git/commits", "git/refs"), "unapproved endpoint")
    if path == "git/refs":
        check(body["ref"] == "refs/heads/" + pilot.LOCK, "not the pilot reservation")
    result = subprocess.run(["gh", "api", "--hostname", "github.com", "-X", "POST",
                             pilot.ROOT + path, "--input", "-"], input=pilot.encode(body),
                            capture_output=True, timeout=25)
    return json.loads(result.stdout)


def submit(manifest, root, claims, read, write, recheck):
    """Two GitHub creates. An uncertain reply permits a read only, never a new POST."""
    check(pilot.lookup(manifest, read) is None, "reservation already present")
    commits = []
    for raw in claims:
        record = write("git/commits", dict(tree=root, parents=[manifest["head"]], message=raw.decode(),
                                           author=dict(name="Codex", email="noreply@github.com")))
        check(re.fullmatch("[0-9a-f]{40}", record["sha"]) and record["message"].encode() == raw and
              record["tree"]["sha"] == root, "unconfirmed contender")
        commits.append(record["sha"])
    check(len(set(commits)) == 2, "two distinct proposals")
    recheck()
    check(pilot.lookup(manifest, read) is None, "new reservation appeared")
    with ThreadPoolExecutor(max_workers=2) as pool:
        futures = [pool.submit(write, "git/refs", dict(ref=manifest["slot"], sha=commit))
                   for commit in commits]
    # Do not use POST replies as proof of ownership.
    winner = pilot.lookup(manifest, read)
    check(winner in claims, "unconfirmed race; reconcile only")
    for future in futures:
        try:
            result = future.result()
            print("create", result.get("ref", result.get("message", "unconfirmed")))
        except (ValueError, OSError, subprocess.SubprocessError):
            print("uncertain response; relying on independent GET")
    check(pilot.lookup(manifest, read) == winner, "reservation changed")
    return winner


def decision(run, head, *, approved, live=True):
    config = admin.setup(live=True)
    ref = pilot.get("git/ref/heads/" + pilot.BRANCH)
    check((ref["object"]["type"], ref["object"]["sha"]) == ("commit", head), "wrong pilot SHA")
    manifest, intent = pilot.evidence(run, head, approved=approved, now=time.time() if live else None)
    check(config["environment"] == manifest["environment"] and config["rules"] == manifest["policy_ids"], "different environment or rules")
    return manifest, intent


def wait_for_review(manifest, digest, read=pilot.get, sleep=time.sleep):
    path = f"actions/runs/{manifest['run']}"
    check(pilot.sha(pilot.encode(manifest)) == digest, "wrong preview")
    delays = iter((5, 15, 30, 60))
    while time.time() < manifest["expires"]:
        try:
            entries = read(path + "/approvals")
            status = read(path)["status"]
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            # One bounded budget for this run. Never repeat a write or reuse a partial read.
            delay = next(delays, None)
            if delay is None:
                raise
            print("Review GET unavailable, retrying reads in", delay, "seconds", flush=True)
            sleep(delay)
            continue
        check(status in ("waiting", "pending", "queued", "in_progress"), "run ended without decision")
        if entries:
            entry, = entries
            check(entry["state"] in ("approved", "pending"), "review rejected")
            if entry["state"] == "approved" and status == "in_progress":
                return  # full live identity and digest checks in decision() before the first write
        sleep(20)
    raise ValueError("review wait expired")


def download(artifact_id):
    check(type(artifact_id) is int and artifact_id > 0, "artifact ID")
    return subprocess.check_output(["gh", "api", "--hostname", "github.com",
                                    pilot.ROOT + f"actions/artifacts/{artifact_id}/zip"], timeout=30)


def recover(manifest, read=pilot.get, fetch=download):
    """Independent custody readback. A reservation, even a verified one, is insufficient."""
    run = manifest["run"]
    page = read(f"actions/runs/{run}/artifacts?per_page=100")
    check(page["total_count"] == len(page["artifacts"]), "artifact pagination")
    records = [a for a in page["artifacts"] if a["name"] == pilot.LABEL]
    check(len(records) == 1, "custody uncertain; never re-sign")
    record, = records
    check(record["expired"] is False and 0 < record["size_in_bytes"] <= 65536
          and record["workflow_run"]["id"] == run and record["workflow_run"]["head_sha"] == manifest["head"],
          "custody origin")
    archive = fetch(record["id"])
    check(record["digest"] == "sha256:" + pilot.sha(archive), "custody digest")
    with ZipFile(BytesIO(archive)) as z:
        info, = z.infolist()
        check(info.filename == "receipt.json" and 0 < info.file_size < 4096, "custody contents")
        receipt = z.read(info)
    return record["id"], record["digest"], pilot.verify_receipt(manifest, receipt, read)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("build", "preview", "reserve", "read"))
    parser.add_argument("--run", type=int)
    parser.add_argument("--digest")
    args = parser.parse_args()
    head, root = build()
    if args.mode == "build":
        print(head, root)
        return
    check(args.run and args.run > 0, "missing run")
    if args.mode == "read":
        manifest, intent = decision(args.run, head, approved=True, live=False)
        owner = pilot.lookup(manifest)
        check(owner is not None, "no reservation")
        record = json.loads(owner)
        check(pilot.proposal(manifest, record["role"], bytes.fromhex(record["public"])) == owner, "owner")
        print("RESERVATION_ONLY", owner.decode())
        print("INERT_CUSTODY_VERIFIED", intent, *recover(manifest))
        return
    if args.mode == "preview":
        manifest, intent = decision(args.run, head, approved=False, live=False)
        pending = pilot.get(f"actions/runs/{args.run}/pending_deployments")
        check(len(pending) == 1 and pending[0]["environment"]["id"] == manifest["environment"]
              and manifest["expires"] > time.time() and pilot.lookup(manifest) is None, "not pending")
        print(f"https://github.com/{pilot.REPO}/actions/runs/{args.run}", intent)
        return
    check(args.digest and re.fullmatch("[0-9a-f]{64}", args.digest), "digest required")
    # Start during the review. Poll only the identified run. No approval or rerun API.
    manifest, _ = decision(args.run, head, approved=False, live=False)
    check(pilot.lookup(manifest) is None, "reservation already present; read only")
    wait_for_review(manifest, args.digest)
    manifest, intent = decision(args.run, head, approved=True)
    check(intent == args.digest, "wrong decision")
    for _ in range(90):
        claims = offers(manifest, pilot.get)
        if claims:
            break
        time.sleep(2)
    else:
        raise ValueError("offers not ready")
    def recheck():
        check(decision(args.run, head, approved=True) == (manifest, intent), "decision drift")
        check(offers(manifest, pilot.get) == claims, "offers changed")
    result = submit(manifest, root, claims, pilot.get, post, recheck)
    print("RESERVATION_ONLY", result.decode())


if __name__ == "__main__":
    main()
