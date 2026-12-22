"""One-off owner utility for Cama's #7956538259. Requires an existing gh session.
Default: read only. --apply: at most two POSTs, never a ref or an approval.
Run as a standalone file with python3 -I, after review. No runtime configuration.
"""
import base64
from datetime import datetime, timezone
import hashlib
import json
import subprocess
import sys
import time
from urllib.parse import quote


REPO = "Arduino89/convoy-mesh"
ROOT = "repos/" + REPO
SLOT = "proposal/lean-inert-cas-101-702-v2"
SOURCE = "70cbd2c194718d610703542bda5f8efb5c93c81f"
FILE = "docs/delivery/inert-slot-rulesets.json.example"
PIN = "0c3c0af26e7af25586e0118a7752855c259e3d54c071c3f4dfefa4e22136394a"
RULES = ROOT + "/rulesets"
EFFECTIVE = ROOT + "/rules/branches/" + quote(SLOT, safe="")
REFS = ROOT + "/git/matching-refs/heads/" + SLOT


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def api(path, body=None):
    cmd = ["gh", "api", "--hostname", "github.com", "-H", "X-GitHub-Api-Version: 2026-03-10", path]
    if body is not None:
        require(path == RULES, "unexpected write destination")
        cmd += ["--method", "POST", "--input", "-"]
    result = subprocess.run(cmd, input=None if body is None else json.dumps(body).encode(),
                            stdout=subprocess.PIPE, check=True, timeout=30)
    return json.loads(result.stdout)


def templates(blob):
    require(hashlib.sha256(blob).hexdigest() == PIN, "different template")
    creation, lock = json.loads(blob)
    return [lock, creation]  # The approved file lists creation first. Install the lock first.


def verify(expected, policies, active, *, nonfork=False):
    """Match the exact declared restrictions to their *effective* repository rule IDs."""
    require(len(policies) == len(expected), "missing or extra policy")
    expected_rules = {}
    seen = set()
    # GitHub omits the upstream-sync setting on this non-fork. Accept only
    # the exact observed pair of bare update rules on the existing lock.
    bare_update = False
    for template in expected:
        policy, = [p for p in policies if p["name"] == template["name"]]
        identity = policy["id"]
        require(type(identity) is int and identity > 0 and identity not in seen, "policy ID")
        seen.add(identity)
        require(policy.get("source_type") == "Repository" and policy["source"] == REPO,
                "wrong policy owner")
        expected_mode = "always" if template["bypass_actors"] else "never"
        if "current_user_can_bypass" in policy:
            require(policy["current_user_can_bypass"] == expected_mode, "unexpected effective bypass")
        for field in ("target", "enforcement", "conditions", "bypass_actors"):
            require(field in policy and policy[field] == template[field], "wrong or hidden " + field)
        require(len(policy["rules"]) == len(template["rules"]), "rule count")
        for rule in template["rules"]:
            if rule["type"] == "update":
                update, = [r for r in policy["rules"] if r["type"] == "update"]
                bare_update = nonfork is True and identity == 30231667 and update == {"type": "update"}
                if not bare_update:
                    require(update == rule and
                            update["parameters"]["update_allows_fetch_and_merge"] is False,
                            "different update rule")
            else:
                require(rule in policy["rules"], "different rule")
            expected_rules[rule["type"]] = identity
    require(len(active) == len(expected_rules), "effective rule count")
    for rule in active:
        require(type(rule["ruleset_id"]) is int and
                expected_rules.pop(rule["type"], None) == rule["ruleset_id"], "effective rule ID")
        if rule["type"] == "update":
            if bare_update:
                require(set(rule) == {"type", "ruleset_id", "ruleset_source_type", "ruleset_source"}
                        and rule["ruleset_source_type"] == "Repository"
                        and rule["ruleset_source"] == REPO, "ambiguous update rule")
            else:
                require(rule.get("parameters") == {"update_allows_fetch_and_merge": False}
                        and rule["parameters"]["update_allows_fetch_and_merge"] is False, "update exception")


def verified_nonfork(repo):
    return (repo.get("id") == 1036940870 and repo.get("full_name") == REPO
            and repo.get("fork") is False and "parent" not in repo and "source" not in repo)


def setup(request, apply=False):
    user = request("user")
    require((user["id"], user["login"], user["type"]) == (152981025, "Arduino89", "User"),
            "wrong identity")
    repo = request(ROOT)
    require(repo["id"] == 1036940870 and repo["full_name"] == REPO, "wrong repository")
    file = request(ROOT + "/contents/" + FILE + "?ref=" + SOURCE)
    require(file["encoding"] == "base64" and file["path"] == FILE, "wrong source")
    ordered = templates(base64.b64decode(file["content"]))
    names = [e["name"] for e in ordered]

    def inspect(pending=None):
        require(request(REFS) == [], "ref occupied or ambiguous")
        listing = request(RULES + "?includes_parents=true&per_page=100")
        require(len(listing) < 100, "ambiguous pagination")
        ids = [r["id"] for r in listing if r["name"] in names]
        require(len(ids) <= 2 and all(type(i) is int and i > 0 for i in ids), "ambiguous IDs")
        if pending is not None and pending not in ids:
            return None
        policies = [request(RULES + "/" + str(i)) for i in ids]
        require([p["id"] for p in policies] == ids, "mismatched detail")
        active = request(EFFECTIVE)
        if pending is not None and not any(r["ruleset_id"] == pending for r in active):
            return None
        verify(ordered[:len(ids)], policies, active, nonfork=verified_nonfork(repo))
        return {p["name"]: p["id"] for p in policies}

    found = inspect()
    if apply:
        for template in ordered[len(found):]:
            require(inspect() == found, "concurrent change")
            result = request(RULES, template)
            found[template["name"]] = result["id"]
            # A new ruleset may not be visible immediately. Never retry a write.
            for delay in (0, 1, 2, 4):
                if delay:
                    time.sleep(delay)
                observed = inspect(result["id"])
                if observed is not None:
                    require(observed == found, "creation not confirmed")
                    break
            else:
                raise ValueError("unconfirmed write, inspect ruleset " + str(result["id"]))
    require(len(found) == 2 and inspect() == found, "setup incomplete")
    return dict(status="CONFIG_ONLY", observed_utc=datetime.now(timezone.utc).isoformat(),
                template_sha256=PIN, ref="refs/heads/" + SLOT, matching_refs=0,
                verified=[dict(id=found[t["name"]], effective=[r["type"] for r in t["rules"]],
                               bypass_actors=t["bypass_actors"]) for t in ordered])


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["--apply"]):
        sys.exit("Usage: python3 -I setup_inert_slot.py [--apply]")
    try:
        print(json.dumps(setup(api, apply=sys.argv[1:] == ["--apply"]), sort_keys=True))
    except (ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"HOLD: {error}. Inspect existing rulesets before any further write.")
