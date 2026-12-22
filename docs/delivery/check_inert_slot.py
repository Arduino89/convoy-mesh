"""Read-only block 3 preflight. Never creates a ref or applies a policy."""
from copy import deepcopy
import base64
import json
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch
from urllib.parse import quote

import setup_inert_slot as owner
from setup_inert_slot import SLOT as BRANCH, REPO, require, templates, verify


REF = "refs/heads/" + BRANCH
WRITER = {"actor_type": "User", "actor_id": 152981025, "bypass_mode": "always"}
APPROVED = templates(Path(__file__).with_name("inert-slot-rulesets.json.example").read_bytes())
RULESETS = [dict(p, id=i, source_type="Repository", source=REPO)
            for i, p in enumerate(reversed(APPROVED), 1)]


def preflight(policies, effective, current, *, nonfork=False):
    require(current == [], "slot present or ambiguous, reconcile only")
    verify(APPROVED, policies, effective, nonfork=nonfork)


def read(path):
    return owner.api(owner.ROOT + "/" + path)


def inspect():
    active = read("rules/branches/" + quote(BRANCH, safe=""))
    current = read("git/matching-refs/heads/" + BRANCH)
    print("effective:", sorted(r["type"] for r in active), "matching refs:", len(current))
    ids = {int(r["ruleset_id"]) for r in active}
    preflight([read(f"rulesets/{i}") for i in sorted(ids)], active, current,
              nonfork=owner.verified_nonfork(owner.api(owner.ROOT)))
    print("CONFIG ONLY. Test create, competing writer, replay, update, delete and readback separately.")


CONTENDERS = {
    "a0bc22b6e54b22e65f4d15b555f5ade07140bbe2": 20,
    "535c2ebfc4750b3d13e6fb43b736f46d648fec8a": 30,
}
CLAIM_FILE = "docs/delivery/inert-cas-fixture-101-702.json"


def expected_claim(sha):
    from check_single_approval import PLAN, encode, fingerprint

    run = CONTENDERS[sha]
    plan = PLAN if run == 20 else dict(PLAN, delivery_run=30, source_sha="f"*40)
    record = dict(fixture="CAS-INERT-ONLY", slot="101/org.example.fixture/702/sign",
                  intent=fingerprint(encode(plan)), run=run, attempt=1)
    return json.dumps(record, separators=(",", ":")).encode() + b"\n"


def reconcile(records, contender, content):
    """Only recognize this caller's own pinned reservation. Never retry an effect."""
    if type(records) is not list or len(records) != 1 or type(records[0]) is not dict:
        return "HOLD"
    obj = records[0].get("object")
    if (records[0].get("ref") == REF and type(obj) is dict and obj.get("type") == "commit"
            and contender in CONTENDERS and obj.get("sha") == contender
            and type(content) is bytes and content == expected_claim(contender)):
        return "RESERVED_ONLY"
    return "HOLD"


def inspect_contenders():
    for sha in CONTENDERS:
        file = read("contents/" + CLAIM_FILE + "?ref=" + sha)
        require(file["encoding"] == "base64" and file["path"] == CLAIM_FILE
                and base64.b64decode(file["content"]) == expected_claim(sha), "wrong claim bytes")
        print("INERT INPUT ONLY", sha, CONTENDERS[sha])


class SlotTest(unittest.TestCase):
    def setUp(self):
        self.rules = [dict(r, ruleset_id=p["id"]) for p in RULESETS for r in p["rules"]]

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

    def test_unrelated_or_swapped_rule_ids(self):
        for ids in ((99, 99, 99), (2, 1, 1), (1, 2, 1)):
            with self.subTest(ids=ids), self.assertRaisesRegex(ValueError, "effective rule ID"):
                preflight(RULESETS, [dict(r, ruleset_id=i) for r, i in zip(self.rules, ids)], [])

    def test_conflicting_bypass_readback(self):
        for index, value in ((0, "never"), (1, "always"), (1, "exempt")):
            policies = deepcopy(RULESETS)
            policies[index]["current_user_can_bypass"] = value
            with self.assertRaisesRegex(ValueError, "effective bypass"):
                preflight(policies, self.rules, [])

    def test_github_nonfork_omission(self):
        lock = dict(deepcopy(RULESETS[1]), id=30231667, current_user_can_bypass="never")
        del lock["rules"][0]["parameters"]
        active = [dict(r, ruleset_id=lock["id"], ruleset_source_type="Repository",
                       ruleset_source=REPO) for r in lock["rules"]]
        repo = dict(id=1036940870, full_name=REPO, fork=False)
        verify(APPROVED[:1], [lock], active, nonfork=owner.verified_nonfork(repo))
        preflight([RULESETS[0], lock], [self.rules[0]] + active, [], nonfork=True)
        for delta in (dict(fork=True), dict(fork=None), dict(parent={}), dict(id=1)):
            with self.subTest(delta=delta), self.assertRaises(ValueError):
                verify(APPROVED[:1], [lock], active, nonfork=owner.verified_nonfork(dict(repo, **delta)))
        for target in ("active", "policy"):
            for value in (True, False, None):
                changed, live = deepcopy(lock), deepcopy(active)
                record = live if target == "active" else changed["rules"]
                record[0]["parameters"] = {"update_allows_fetch_and_merge": value}
                with self.subTest(target=target, value=value), self.assertRaises(ValueError):
                    verify(APPROVED[:1], [changed], live, nonfork=True)

    def test_uncertain_result(self):
        for sha in CONTENDERS:
            other, = set(CONTENDERS) - {sha}
            winner = dict(ref=REF, object=dict(type="commit", sha=sha))
            claim = expected_claim(sha)
            self.assertEqual(reconcile([winner], sha, claim), "RESERVED_ONLY")
            self.assertEqual(reconcile([winner], other, expected_claim(other)), "HOLD")
            for bad in (claim + b"!", expected_claim(other), claim.replace(b'"attempt":1', b'"attempt":2')):
                self.assertEqual(reconcile([winner], sha, bad), "HOLD")
            for uncertain in ([], [winner, winner], [dict(winner, ref="other")], [dict(ref=REF)], None):
                self.assertEqual(reconcile(uncertain, sha, claim), "HOLD")


class OwnerSetupTest(unittest.TestCase):
    """In-memory protocol doubles only. No gh, session, or network in these tests."""
    def setUp(self):
        self.created = []
        self.policies = {}
        self.refs = []
        self.hide_bypass = False
        self.lost = False
        self.user_id = 152981025
        self.blob = Path(__file__).with_name("inert-slot-rulesets.json.example").read_bytes()

    def request(self, path, body=None):
        if body is not None:
            self.assertEqual(path, owner.RULES)
            self.created.append(deepcopy(body))
            number = len(self.created)
            self.policies[number] = dict(deepcopy(body), id=number, source_type="Repository", source=REPO)
            if self.lost:
                raise TimeoutError("lost after write")
            return dict(id=number)
        if path == "user":
            return dict(id=self.user_id, login="Arduino89", type="User")
        if path == owner.ROOT:
            return dict(id=1036940870, full_name=REPO)
        if path == owner.ROOT + "/contents/" + owner.FILE + "?ref=" + owner.SOURCE:
            return dict(path=owner.FILE, encoding="base64", content=base64.b64encode(self.blob))
        if path == owner.REFS:
            return self.refs
        if path == owner.RULES + "?includes_parents=true&per_page=100":
            return list(self.policies.values())
        if path.startswith(owner.RULES + "/"):
            detail = deepcopy(self.policies[int(path.split("/")[-1])])
            if self.hide_bypass:
                del detail["bypass_actors"]
            return detail
        if path == owner.EFFECTIVE:
            return [dict(r, ruleset_id=i) for i, p in self.policies.items() for r in p["rules"]]
        self.fail(path)

    def test_default_read_only_order_and_reentry(self):
        with self.assertRaisesRegex(ValueError, "incomplete"):
            owner.setup(self.request)
        self.assertFalse(self.created)
        receipt = owner.setup(self.request, apply=True)
        self.assertEqual(receipt["status"], "CONFIG_ONLY")
        self.assertEqual(receipt["matching_refs"], 0)
        self.assertEqual(self.created, APPROVED)
        self.assertEqual(self.created[0]["bypass_actors"], [])
        self.assertEqual(self.created[1]["bypass_actors"], [WRITER])
        owner.setup(self.request, apply=True)
        self.assertEqual(len(self.created), 2)

    @patch("setup_inert_slot.time.sleep")
    def test_eventual_readback_no_duplicate_post(self, pause):
        stale = {1, 2}
        def delayed(path, body=None):
            data = self.request(path, body)
            count = len(self.created)
            if path == owner.EFFECTIVE and count in stale:
                stale.remove(count)
                return []
            return data
        owner.setup(delayed, apply=True)
        self.assertEqual(pause.call_count, 2)
        self.assertEqual(self.created, APPROVED)

    def test_partial_readback_never_continues_blindly(self):
        self.hide_bypass = True
        with self.assertRaisesRegex(ValueError, "hidden"):
            owner.setup(self.request, apply=True)
        self.assertEqual(self.created, APPROVED[:1])

    def test_lost_response_stops_then_reconciles(self):
        self.lost = True
        with self.assertRaises(TimeoutError):
            owner.setup(self.request, apply=True)
        self.assertEqual(self.created, APPROVED[:1])
        self.lost = False
        owner.setup(self.request, apply=True)
        self.assertEqual(self.created, APPROVED)

    def test_wrong_actor_occupied_or_wrong_template(self):
        for key, value in (("user_id", 1), ("refs", [dict(ref=REF)]), ("blob", self.blob + b"!")):
            before = getattr(self, key)
            setattr(self, key, value)
            with self.subTest(key=key), self.assertRaises(ValueError):
                owner.setup(self.request, apply=True)
            self.assertFalse(self.created)
            setattr(self, key, before)


if __name__ == "__main__":
    if sys.argv[1:] in (["--live"], ["--claims"]):
        try:
            if sys.argv[1] == "--live":
                inspect()
            else:
                inspect_contenders()
        except (KeyError, ValueError, TypeError, subprocess.SubprocessError, OSError) as exc:
            print("HOLD:", exc, file=sys.stderr)
            sys.exit(2)
    else:
        unittest.main()
