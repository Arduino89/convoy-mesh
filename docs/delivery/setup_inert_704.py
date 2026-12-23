"""Owner setup after explicit GO only. No ref, secret, release, approval or existing policy writes."""
import json
import subprocess
import sys
import time
from urllib.parse import quote

REPO = "Arduino89/convoy-mesh"
BRANCH = "proposal/lean-pilot-704"
LOCK = "proposal/lean-reservation-704"
ENV = "lean-inert-review-704"
ACTOR = 152981025
REFS = ["refs/heads/" + b for b in (BRANCH, LOCK)]
SETTINGS = dict(prevent_self_review=False, reviewers=[dict(type="User", id=ACTOR)],
                deployment_branch_policy=dict(protected_branches=False, custom_branch_policies=True))
POLICY = dict(type="branch", name=BRANCH)
TARGET = dict(target="branch", enforcement="active",
              conditions=dict(ref_name=dict(include=REFS, exclude=[])))
LOCKDOWN = dict(TARGET, name="Inert 704 immutable", bypass_actors=[],
                rules=[dict(type="update", parameters=dict(update_allows_fetch_and_merge=False)),
                       dict(type="deletion")])
CREATION = dict(TARGET, name="Inert 704 owner create", rules=[dict(type="creation")],
                bypass_actors=[dict(actor_type="User", actor_id=ACTOR, bypass_mode="always")])
ENV_PATH = "environments/" + ENV
BRANCH_PATH = ENV_PATH + "/deployment-branch-policies"
WRITES = [("POST", "rulesets", LOCKDOWN), ("POST", "rulesets", CREATION),
          ("PUT", ENV_PATH, SETTINGS), ("POST", BRANCH_PATH, POLICY)]


def check(ok, reason):
    if not ok:
        raise ValueError(reason)


def api(path, method="GET", body=None):
    target = "repos/" + REPO + ("/" + path if path else "")
    cmd = ["gh", "api", "--hostname", "github.com", "-H", "X-GitHub-Api-Version: 2026-03-10",
           "user" if path == "user" else target]
    if method != "GET":
        check((method, path, body) in WRITES, "outside setup")
        cmd += ["--method", method, "--input", "-"]
    return json.loads(subprocess.check_output(cmd, timeout=30,
                      input=None if body is None else json.dumps(body).encode()))


def policies(request, repo, *, pending=None):
    listed = request("rulesets?includes_parents=true&per_page=100")
    check(len(listed) < 100, "pagination")
    ids = {}
    for expected in (LOCKDOWN, CREATION):
        items = [r for r in listed if r["name"] == expected["name"]]
        if not items:
            continue
        row, = items
        i = row["id"]
        check(type(i) is int and i > 0 and i not in ids.values(), "ruleset ID")
        r = request("rulesets/" + str(i))
        check((r["id"], r["source_type"], r["source"], r["name"]) ==
              (i, "Repository", REPO, expected["name"]), "ruleset owner")
        check(r["conditions"] == TARGET["conditions"] and r["target"] == "branch"
              and r["enforcement"] == "active" and r["bypass_actors"] == expected["bypass_actors"]
              and r["current_user_can_bypass"] == ("never" if expected is LOCKDOWN else "always"),
              "scope or bypass")
        nonfork = repo["fork"] is False and "parent" not in repo and "source" not in repo
        expected_types = {v["type"]: v for v in expected["rules"]}
        check(len(r["rules"]) == len(expected_types), "rule count")
        for rule in r["rules"]:
            key = rule["type"]
            wanted = expected_types.pop(key)
            if key == "update" and nonfork and rule == {"type": "update"}:
                wanted = rule  # observed GitHub representation on this non-fork
            check(rule == wanted, "rule parameters")
            ids[key] = i
    check(not ("creation" in ids and "update" not in ids), "creation without lock")
    if pending and pending not in ids.values():
        return None
    for branch in (BRANCH, LOCK):
        effective = request("rules/branches/" + quote(branch, safe=""))
        if pending and not any(r["ruleset_id"] == pending for r in effective):
            return None
        check(len(effective) == len(ids) and {r["type"]: r["ruleset_id"] for r in effective} == ids,
              "effective rule IDs")
        for rule in effective:
            check(rule["ruleset_source"] == REPO and rule["ruleset_source_type"] == "Repository",
                  "foreign ruleset")
            if rule["type"] == "update":
                if "parameters" in rule:
                    check(rule["parameters"]["update_allows_fetch_and_merge"] is False, "update exception")
                else:
                    check(repo["fork"] is False and "parent" not in repo and "source" not in repo,
                          "missing fork policy")
    return ids


def inspect_env(request):
    page = request("environments?per_page=100")
    check(page["total_count"] == len(page["environments"]), "environment pagination")
    hits = [e for e in page["environments"] if e["name"].lower() == ENV.lower()]
    if not hits:
        return None, False
    entry, = hits
    env = request(ENV_PATH)
    check(env["name"] == ENV and env["id"] == entry["id"] and
          env["deployment_branch_policy"] == SETTINGS["deployment_branch_policy"], "environment")
    rules = env["protection_rules"]
    check(sorted(r["type"] for r in rules) in
          (["required_reviewers"], ["branch_policy", "required_reviewers"]), "environment protections")
    review, = [r for r in rules if r["type"] == "required_reviewers"]
    who, = review["reviewers"]
    check(review["type"] == "required_reviewers" and review["prevent_self_review"] is False and
          who["type"] == "User" and who["reviewer"]["id"] == ACTOR, "reviewer")
    page = request(BRANCH_PATH)
    check(page["total_count"] == len(page["branch_policies"]) <= 1, "too many branches")
    if page["total_count"]:
        b, = page["branch_policies"]
        check((b["type"], b["name"]) == ("branch", BRANCH), "branch scope")
    return env, bool(page["total_count"])


def setup(request=api, *, apply=False, live=False):
    check(not (live and apply), "no live changes")
    user, repo = request("user"), request("")
    check((user["id"], user["type"], user["login"]) == (ACTOR, "User", "Arduino89"), "actor")
    check(repo["id"] == 1036940870 and repo["full_name"] == REPO and repo["private"] is False
          and repo["fork"] is False, "wrong repository")
    def empty():
        for branch in (BRANCH, LOCK):
            check(request("git/matching-refs/heads/" + branch) == [], "ref occupied")
    if not live:
        empty()
    ids = policies(request, repo)
    env, scoped = inspect_env(request)
    if apply:
        for kind, body in (("update", LOCKDOWN), ("creation", CREATION)):
            if kind in ids:
                continue
            empty()
            check(policies(request, repo) == ids, "concurrent ruleset change")
            created = request("rulesets", "POST", body)["id"]
            for delay in (0, 1, 2, 4):
                time.sleep(delay)
                after = policies(request, repo, pending=created)
                if after is not None:
                    check(after.get(kind) == created and all(after.get(k) == v for k, v in ids.items()),
                          "post-write mismatch")
                    ids = after
                    break
            else:
                raise ValueError("unconfirmed ruleset")
        empty()
        if env is None:
            check(inspect_env(request)[0] is None, "environment appeared")
            created = request(ENV_PATH, "PUT", SETTINGS)["id"]
            env, scoped = inspect_env(request)
            check(env and env["id"] == created, "unconfirmed environment")
        if not scoped:
            empty()
            current, has_scope = inspect_env(request)
            check(current and current["id"] == env["id"] and not has_scope, "concurrent environment change")
            request(BRANCH_PATH, "POST", POLICY)
    env, scoped = inspect_env(request)
    check(env and scoped and set(ids) == {"creation", "update", "deletion"} and
          policies(request, repo) == ids, "setup incomplete")
    check(env["can_admins_bypass"] is False,
          "Settings > Environments > lean-inert-review-704 > clear Allow administrators to bypass configured protection rules, save, then check without --apply")
    if not live:
        empty()
    return dict(status="CONFIG_ONLY", environment=env["id"], rules=ids, reviewer=ACTOR,
                branch=BRANCH, slot=LOCK)


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["--apply"]):
        sys.exit("usage: python3 -I setup_inert_704.py [--apply]")
    try:
        print(json.dumps(setup(apply=sys.argv[1:] == ["--apply"])))
    except (ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"HOLD: {error}. Read existing state before another write.")
