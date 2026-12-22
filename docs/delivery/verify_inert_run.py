"""Audit the fixed block-1 experiment from independent GitHub REST responses.

Run from a reviewed revision. No write, token, secrets or repository checkout by CI.
This receipt can never authorize a release.
"""
import json
from urllib.request import urlopen


RUN = 51089574775
HEAD = "b754873ef72ff74eaf9db155b26b909d5b5e928d"
CONTROL = "76cb1ec4ed7b3cdd34d349f5a5f6bb7e49e56eea"
BRANCH = "proposal/lean-one-approval-20261222"
REPO = "Arduino89/convoy-mesh"
CHECK = "Bind push identity and verify inert source bytes"
JOBS = {
    "allowed / check": (157755744886, CHECK),
    "rejected / check": (157755745560, CHECK),
    "allowed / consume": (157755813739, "Record inert handoff only"),
    "rejected / consume": (157755831892, None),
    "evidence": (157755881527, "Require actual handoff and refusal of the other commit"),
}


def require(condition, label):
    if not condition:
        raise ValueError(f"unverified {label}")


def verify(run, page):
    for key in ("repository", "head_repository"):
        require(run[key]["id"] == 1036940870 and run[key]["full_name"] == REPO, key)
    for key in ("actor", "triggering_actor"):
        require(run[key]["id"] == 152981025 and run[key]["login"] == "Arduino89", key)
    require(run["id"] == RUN and run["workflow_id"] == 464077967 and
            run["event"] == "push" and run["path"] == ".github/workflows/lean-inert-probe.yml" and
            run["head_branch"] == BRANCH and run["head_sha"] == HEAD and run["run_attempt"] == 1 and
            run["status"] == "completed" and run["conclusion"] == "success", "caller")
    control, = run["referenced_workflows"]
    require(control["sha"] == CONTROL and control["path"] ==
            f"{REPO}/.github/workflows/lean-inert-control.yml@{CONTROL}", "control")
    jobs = page["jobs"]
    require(page["total_count"] == len(jobs) == len(JOBS) and
            {j["name"] for j in jobs} == set(JOBS), "job set")
    for job in jobs:
        name = job["name"]
        identity, step = JOBS[name]
        require(job["id"] == identity and job["head_sha"] == HEAD and job["run_id"] == RUN and
                job["run_attempt"] == 1 and job["status"] == "completed", name)
        if step is None:
            require(job["conclusion"] == "skipped" and not job["steps"], name)
        else:
            require(job["conclusion"] == "success" and job["labels"] == ["ubuntu-24.04"] and
                    [s["name"] for s in job["steps"]] == ["Set up job", step, "Complete job"] and
                    all(s["status"] == "completed" and s["conclusion"] == "success"
                        for s in job["steps"]), name)


def check_receipt(run, page):
    """Use only the GitHub response for this fixed run. No live queries in unit tests."""
    from copy import deepcopy
    verify(run, page)
    page = dict(page, jobs=sorted(page["jobs"], key=lambda j: j["id"]))
    for path, replacement in [
        (("actor", "id"), 1), (("run_attempt",), 2), (("head_sha",), "0" * 40),
        (("referenced_workflows", 0, "sha"), "0" * 40),
        (("jobs", 0, "steps", 1, "conclusion"), "skipped"),
        (("jobs", 3, "conclusion"), "success"),
    ]:
        changed = deepcopy({**run, **page})
        obj = changed
        for key in path[:-1]:
            obj = obj[key]
        obj[path[-1]] = replacement
        try:
            verify(changed, changed)
        except ValueError:
            continue
        raise AssertionError(path)


if __name__ == "__main__":
    def fetch(suffix):
        with urlopen(f"https://api.github.com/repos/{REPO}/actions/runs/{RUN}{suffix}", timeout=15) as f:
            return json.load(f)
    check_receipt(fetch(""), fetch("/jobs"))
    print(f"INERT_ONLY {RUN}/1 PASS")
