"""Read-only block 3 preflight. Never creates a ref or applies a policy."""
from copy import deepcopy
import json
from pathlib import Path
import subprocess
import sys
import unittest
from urllib.parse import quote


BRANCH = "proposal/lean-inert-cas-101-702-v2"
REF = "refs/heads/" + BRANCH
WRITER = {"actor_type": "User", "actor_id": 152981025, "bypass_mode": "always"}
RULESETS = json.loads(Path(__file__).with_name("inert-slot-rulesets.json.example").read_text())
TYPES = {"creation", "update", "deletion"}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def preflight(policies, effective, current):
    require(current == [], "slot present or ambiguous, reconcile only")
    require(len(policies) == 2, "need separate creation and immutability policies")
    by_scope = {}
    for policy in policies:
        require(policy["target"] == "branch" and policy["enforcement"] == "active", "not enforced")
        require(policy["conditions"] == {"ref_name": {"include": [REF], "exclude": []}}, "wrong scope")
        scope = frozenset(rule["type"] for rule in policy["rules"])
        require(len(scope) == len(policy["rules"]), "repeated rule")
        require("bypass_actors" in policy, "bypass list unavailable")
        by_scope[scope] = policy
    creator = by_scope.get(frozenset({"creation"}))
    lock = by_scope.get(frozenset({"update", "deletion"}))
    require(creator and creator["bypass_actors"] == [WRITER], "wrong creation authority")
    require(lock and lock["bypass_actors"] == [], "lock missing or bypassable")
    for group in (lock["rules"], effective):
        for rule in group:
            if rule["type"] == "update":
                require(rule["parameters"]["update_allows_fetch_and_merge"] is False, "update exception")
    require(len(effective) == 3 and {r["type"] for r in effective} == TYPES, "inactive rules")


def read(path):
    out = subprocess.check_output(["gh", "api", "--method", "GET",
                                   "repos/Arduino89/convoy-mesh/" + path], timeout=20)
    return json.loads(out)


def inspect():
    active = read("rules/branches/" + quote(BRANCH, safe=""))
    current = read("git/matching-refs/heads/" + BRANCH)
    print("effective:", sorted(r["type"] for r in active), "matching refs:", len(current))
    ids = {int(r["ruleset_id"]) for r in active}
    preflight([read(f"rulesets/{i}") for i in sorted(ids)], active, current)
    print("CONFIG ONLY. Test create, competing writer, replay, update, delete and readback separately.")


def reconcile(records):
    """A missing response never authorizes a second effect."""
    if len(records) != 1 or records[0].get("ref") != REF:
        return "HOLD"
    obj = records[0].get("object", {})
    if obj.get("type") == "commit" and obj.get("sha") in (
            "a0bc22b6e54b22e65f4d15b555f5ade07140bbe2", "535c2ebfc4750b3d13e6fb43b736f46d648fec8a"):
        return "RESERVED_ONLY"
    return "HOLD"


class SlotTest(unittest.TestCase):
    def setUp(self):
        self.rules = [r for p in RULESETS for r in p["rules"]]

    def test_scoped_example(self):
        preflight(RULESETS, self.rules, [])

    def test_absence_bypass_and_drift(self):
        for mutation in ("absent", "bypass", "hidden", "writer", "scope", "inactive", "merge",
                         "no-delete-rule", "ineffective", "occupied"):
            policies, active, refs = deepcopy(RULESETS), self.rules, []
            if mutation == "absent":
                policies, active = [], []
            elif mutation == "bypass":
                policies[1]["bypass_actors"] = [WRITER]
            elif mutation == "hidden":
                del policies[1]["bypass_actors"]
            elif mutation == "writer":
                policies[0]["bypass_actors"][0]["actor_id"] = 1
            elif mutation == "scope":
                policies[1]["conditions"]["ref_name"]["include"] = ["~ALL"]
            elif mutation == "inactive":
                policies[0]["enforcement"] = "evaluate"
            elif mutation == "merge":
                policies[1]["rules"][0]["parameters"]["update_allows_fetch_and_merge"] = True
            elif mutation == "no-delete-rule":
                policies[1]["rules"].pop()
            elif mutation == "ineffective":
                active = active[:-1]
            else:
                refs = [{"ref": REF}]
            with self.subTest(mutation=mutation), self.assertRaises(ValueError):
                preflight(policies, active, refs)

    def test_uncertain_result(self):
        winner = dict(ref=REF, object=dict(type="commit", sha="535c2ebfc4750b3d13e6fb43b736f46d648fec8a"))
        self.assertEqual(reconcile([winner]), "RESERVED_ONLY")
        for uncertain in ([], [winner, winner], [dict(winner, ref="other")], [dict(ref=REF)]):
            self.assertEqual(reconcile(uncertain), "HOLD")


if __name__ == "__main__":
    if sys.argv[1:] == ["--live"]:
        try:
            inspect()
        except (KeyError, ValueError, TypeError, subprocess.SubprocessError, OSError) as exc:
            print("HOLD:", exc, file=sys.stderr)
            sys.exit(2)
    else:
        unittest.main()
