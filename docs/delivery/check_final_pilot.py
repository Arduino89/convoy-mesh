"""No network or real review. Exercise 704 with a local Git server and distinct disks."""
from contextlib import chdir
from copy import deepcopy
from datetime import datetime, timezone
from io import BytesIO
from zipfile import ZipFile
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from cryptography.exceptions import InvalidSignature
import yaml
import inert_pilot as p
import pilot_relay as relay
import setup_inert_704 as admin


class Setup(unittest.TestCase):
    def setUp(self):
        self.policies = []
        self.environment = None
        self.branches = []
        self.writes = []
        self.busy = False

    def request(self, path, method="GET", body=None):
        if method != "GET":
            self.writes.append((method, path, body))
            if path == "rulesets":
                r = dict(deepcopy(body), id=len(self.policies)+1, source_type="Repository", source=p.REPO,
                         current_user_can_bypass="always" if self.policies else "never")
                if not self.policies:
                    del r["rules"][0]["parameters"]
                self.policies.append(r)
                return r
            if path == admin.ENV_PATH:
                self.assertIsNone(self.environment)
                rule = dict(type="required_reviewers", prevent_self_review=False,
                            reviewers=[dict(type="User", reviewer=dict(id=admin.ACTOR))])
                self.environment = dict(body, id=95, name=p.ENV, can_admins_bypass=True,
                                        protection_rules=[rule])
                return self.environment
            self.assertEqual(path, admin.BRANCH_PATH)
            self.branches.append(body)
            return body
        if path.startswith("git/matching-refs"):
            return [dict(ref="occupied")] if self.busy else []
        if path.startswith("rules/branches/"):
            return [dict(r, ruleset_id=item["id"], ruleset_source=p.REPO, ruleset_source_type="Repository")
                    for item in self.policies for r in item["rules"]]
        if path.startswith("rulesets/"):
            return self.policies[int(path.split("/")[-1])-1]
        if path.startswith("rulesets?"):
            return self.policies
        if path.startswith("environments?"):
            return dict(total_count=int(bool(self.environment)),
                        environments=[self.environment] if self.environment else [])
        return {"": dict(full_name=p.REPO, private=False, id=p.REPO_ID, fork=False),
                "user": dict(login=p.LOGIN, id=admin.ACTOR, type="User"),
                admin.ENV_PATH: self.environment,
                admin.BRANCH_PATH: dict(total_count=len(self.branches), branch_policies=self.branches)}[path]

    def test_scoped_setup_and_no_replay(self):
        with self.assertRaisesRegex(ValueError, "setup incomplete"):
            admin.setup(self.request)
        self.assertFalse(self.writes)
        with self.assertRaisesRegex(ValueError, "Allow administrators"):
            admin.setup(self.request, apply=True)
        self.assertEqual(self.writes, admin.WRITES)
        self.environment["can_admins_bypass"] = False
        config = admin.setup(self.request, apply=True)
        self.assertEqual(config["rules"], dict(creation=2, update=1, deletion=1))
        self.assertEqual(len(self.writes), 4)
        self.policies[0]["bypass_actors"] = self.policies[1]["bypass_actors"]
        with self.assertRaisesRegex(ValueError, "bypass"):
            admin.setup(self.request, apply=True)
        self.assertEqual(len(self.writes), 4)

    def test_no_write_to_occupied_slot(self):
        self.busy = True
        with self.assertRaisesRegex(ValueError, "occupied"):
            admin.setup(self.request, apply=True)
        self.assertEqual(self.writes, [])

    def test_explicit_branch_rule_and_no_other_protections(self):
        with self.assertRaisesRegex(ValueError, "Allow administrators"):
            admin.setup(self.request, apply=True)
        self.environment["can_admins_bypass"] = False
        self.environment["protection_rules"].append(dict(id=36, type="branch_policy"))
        self.assertEqual(admin.setup(self.request)["environment"], self.environment["id"])
        self.environment["protection_rules"].append(dict(id=37, type="unexpected"))
        with self.assertRaises(ValueError):
            admin.setup(self.request, apply=True)
        self.assertEqual(self.writes, admin.WRITES)


class Integrated(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.enterContext(patch.dict(os.environ, {"PATH": os.environ["PATH"], "HOME": temp.name,
                       "GIT_CONFIG_NOSYSTEM": "1"}, clear=True))
        self.enterContext(patch.object(p, "OWNER", 17))
        self.enterContext(patch.object(p, "LOGIN", "fixture-only"))
        self.enterContext(chdir(self.root))
        relay.git("init", "--quiet", "--template=")
        self.head, self.tree = relay.build()
        relay.git("update-ref", "HEAD", self.head)
        self.actor = dict(type="User", login=p.LOGIN, id=p.OWNER)
        repo = dict(id=p.REPO_ID, full_name=p.REPO)
        self.run = dict(id=19, repository=repo, head_repository=repo, actor=self.actor, event="push",
                        triggering_actor=self.actor, workflow_id=24, head_sha=self.head, head_branch=p.BRANCH,
                        run_attempt=1, path=p.FLOW, status="in_progress",
                        created_at=datetime.now(timezone.utc).isoformat())
        self.jobs = [dict(id=30+i, name="claim-"+role, status="in_progress", head_sha=self.head,
                          runner_id=51+i, run_id=19, run_attempt=1,
                          steps=[dict(name="Publish public offer", conclusion="success")])
                     for i, role in enumerate(p.ROLES)]
        self.offers = []
        self.env = dict(id=41, name=p.ENV, can_admins_bypass=False,
                        protection_rules=[dict(type="branch_policy"), dict(type="required_reviewers", prevent_self_review=False,
                                              reviewers=[dict(type="User", reviewer=self.actor)])],
                        deployment_branch_policy=admin.SETTINGS["deployment_branch_policy"])
        self.review = []
        self.manifest, self.intent = p.evidence(19, self.head, approved=False, read=self.read)
        self.event = self.root / "event"
        self.event.write_bytes(p.encode(dict(created=True, deleted=False, forced=False,
                                             after=self.head, repository=repo, sender=self.actor)))
        self.posts = []

    def git(self, *args):
        return relay.git("-C", str(self.root), *args)

    def read(self, path):
        if path.startswith("rules/branches/"):
            return [dict(type=kind, ruleset_id=i, ruleset_source_type="Repository", ruleset_source=p.REPO)
                    for kind, i in [("creation", 2), ("update", 1), ("deletion", 1)]]
        if path == "git/matching-refs/heads/" + p.LOCK:
            value = self.git("for-each-ref", "--format=%(objectname)", "refs/heads/"+p.LOCK)
            return [dict(ref="refs/heads/"+p.LOCK, object=dict(type="commit", sha=value))] if value else []
        if path.startswith("git/commits/"):
            h = path.split("/")[-1]
            parents = self.git("show", "-s", "--format=%P", h).split()
            return dict(sha=h, parents=[dict(sha=x) for x in parents],
                        tree=dict(sha=self.git("rev-parse", h+"^{tree}")),
                        message=self.git("show", "-s", "--format=%B", h))
        return {"actions/runs/19": self.run, "actions/runs/19/approvals": self.review,
                "actions/runs/19/attempts/1/jobs?per_page=100": dict(total_count=len(self.jobs), jobs=self.jobs),
                "actions/runs/19/artifacts?per_page=100": dict(total_count=len(self.offers), artifacts=self.offers),
                admin.ENV_PATH: self.env, admin.BRANCH_PATH: dict(total_count=1, branch_policies=[admin.POLICY])
                }[path]

    def write(self, path, body):
        self.posts.append(path)
        if path == "git/commits":
            h = self.git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                         "commit-tree", body["tree"], "-p", body["parents"][0], "-m", body["message"])
            return dict(sha=h, tree=dict(sha=body["tree"]), message=body["message"])
        self.assertEqual(path, "git/refs")
        self.assertEqual(body["ref"], "refs/heads/" + p.LOCK)
        result = subprocess.run(["git", "-C", str(self.root), "update-ref", "--stdin"], timeout=8,
                                input="create {ref} {sha}\n".format(**body), text=True, capture_output=True)
        if result.returncode:
            return dict(message="already exists")
        raise TimeoutError("lost create response on winner")

    def step(self, role, mode):
        work = self.root / role
        work.mkdir(exist_ok=True)
        context = dict(GITHUB_RUN_ID="19", GITHUB_RUN_ATTEMPT="1", GITHUB_SHA=self.head,
                       GITHUB_EVENT_PATH=str(self.event), GITHUB_EVENT_NAME="push", GITHUB_REPOSITORY=p.REPO,
                       GITHUB_REF="refs/heads/"+p.BRANCH, GITHUB_WORKFLOW_SHA=self.head,
                       GITHUB_WORKFLOW_REF=f"{p.REPO}/{p.FLOW}@refs/heads/{p.BRANCH}",
                       RUNNER_TEMP=str(work), ROLE=role, GITHUB_OUTPUT=str(work/"outputs"),
                       GITHUB_STEP_SUMMARY=str(work/"summary"), INTENT=self.intent)
        with chdir(work), patch.dict(os.environ, context):
            p.runner(mode, self.read)

    def prepare(self):
        self.step("preview", "preview")
        self.assertEqual((self.root/"preview/outputs").read_text().strip(), "intent="+self.intent)
        self.review = [dict(state="approved", user=self.actor, comment=self.intent,
                            environments=[dict(id=41, name=p.ENV)])]
        self.step("review", "gate")
        for role in p.ROLES:
            self.step(role, "offer")
            offer = json.loads((self.root/role/"offer.json").read_bytes())
            self.offers.append(dict(name="offer-"+role+"-"+offer["public"], expired=False,
                                    size_in_bytes=512, workflow_run=dict(id=19, head_sha=self.head)))
        return relay.offers(self.manifest, self.read)

    def test_full_chain_lost_reply_and_recovery(self):
        offers = self.prepare()
        result = relay.submit(self.manifest, self.tree, offers, self.read, self.write,
                              lambda: self.assertEqual(offers, relay.offers(self.manifest, self.read)))
        winner = json.loads(result)["role"]
        for role in p.ROLES:
            self.step(role, "consume")
            self.assertEqual((self.root/role/"receipt.json").exists(), role == winner)
            self.assertFalse((self.root/role/"pilot-704-private").exists())
        self.assertEqual(self.posts.count("git/refs"), 2)
        with self.assertRaisesRegex(ValueError, "already present"):
            relay.submit(self.manifest, self.tree, offers, self.read, self.write, self.fail)
        self.assertEqual(len(self.posts), 4)
        raw = (self.root/winner/"receipt.json").read_bytes()
        (self.root/"recover").mkdir()
        (self.root/"recover/receipt.json").write_bytes(raw)
        self.step("recover", "verify")
        self.step("recover", "verify")
        with self.assertRaises(FileNotFoundError):
            self.step(winner, "consume")
        with self.assertRaises(InvalidSignature):
            p.verify_receipt(self.manifest, p.encode(dict(json.loads(raw), signature="00"*64)), self.read)

    def test_external_recovery_requires_original_custody(self):
        offers = self.prepare()
        owner = relay.submit(self.manifest, self.tree, offers, self.read, self.write, lambda: None)
        role = json.loads(owner)["role"]
        self.step(role, "consume")
        raw = (self.root/role/"receipt.json").read_bytes()
        with self.assertRaisesRegex(ValueError, "never re-sign"):
            relay.recover(self.manifest, self.read, self.fail)
        buf = BytesIO()
        with ZipFile(buf, "w") as archive:
            archive.writestr("receipt.json", raw)
        data = buf.getvalue()
        item = dict(self.offers[0], id=45, name=p.LABEL, digest="sha256:"+p.sha(data), size_in_bytes=len(data))
        self.offers.append(item)
        self.assertEqual(relay.recover(self.manifest, self.read, lambda i: data),
                         (45, item["digest"], p.sha(raw)))
        with self.assertRaisesRegex(ValueError, "custody digest"):
            relay.recover(self.manifest, self.read, lambda i: data + b"x")
        with patch.dict(item, expired=True), self.assertRaisesRegex(ValueError, "origin"):
            relay.recover(self.manifest, self.read, self.fail)
        self.assertEqual(len(self.posts), 4)

    def test_review_transport_loss_before_any_write(self):
        self.prepare()
        failures = [subprocess.CalledProcessError(1, ["gh", "api", "approvals"])]
        delays = []
        def disconnected(path):
            if failures:
                raise failures.pop()
            return self.read(path)
        relay.wait_for_review(self.manifest, self.intent, disconnected, delays.append)
        self.assertEqual(delays, [5])
        def offline(path):
            raise subprocess.CalledProcessError(1, ["gh", "api", "approvals"])
        delays.clear()
        with self.assertRaises(subprocess.CalledProcessError):
            relay.wait_for_review(self.manifest, self.intent, offline, delays.append)
        self.assertEqual(delays, [5, 15, 30, 60])
        self.assertFalse(self.posts)

    def test_empty_note_diagnostic_and_copyable_digest(self):
        self.prepare()
        self.review[0]["comment"] = ""
        with self.assertRaisesRegex(ValueError, "empty review comment"):
            self.step("review", "gate")
        self.assertIn("\n```\n"+self.intent+"\n```", (self.root/"preview/summary").read_text())
        self.assertFalse(self.posts)

    def test_review_visibility_lag_and_rejection(self):
        self.prepare()
        states = iter(["waiting", "queued", "in_progress"])
        self.run["status"] = next(states)
        def wait(_):
            self.run["status"] = next(states)
        relay.wait_for_review(self.manifest, self.intent, self.read, wait)
        with patch.dict(self.review[0], state="rejected"), self.assertRaisesRegex(ValueError, "rejected"):
            relay.wait_for_review(self.manifest, self.intent, self.read, self.fail)
        with self.assertRaisesRegex(ValueError, "wrong preview"):
            relay.wait_for_review(self.manifest, "0"*64, self.fail, self.fail)
        self.assertFalse(self.posts)

    def test_uncertain_signature_before_custody_no_replay(self):
        offers = self.prepare()
        owner = relay.submit(self.manifest, self.tree, offers, self.read, self.write, lambda: None)
        role = json.loads(owner)["role"]
        with patch.object(p, "verify_receipt", side_effect=OSError("lost before receipt")), self.assertRaises(OSError):
            self.step(role, "consume")
        self.assertTrue((self.root/role/"pilot-704-spent").exists())
        self.assertFalse((self.root/role/"receipt.json").exists())
        with self.assertRaises(FileNotFoundError):
            self.step(role, "consume")
        with self.assertRaisesRegex(ValueError, "late worker"):
            self.step(role, "offer")
        self.assertEqual(len(self.posts), 4)

    def test_wrong_context_or_decision(self):
        self.prepare()
        for change in (dict(run_attempt=2), dict(id=20), dict(head_branch="other"),
                       dict(head_sha="1"*40), dict(triggering_actor=dict(self.actor, id=99))):
            with patch.dict(self.run, change), self.assertRaises(ValueError):
                self.step("review", "gate")
        for change in (dict(comment=self.intent + " "), dict(state="rejected"), dict(comment=""),
                       dict(user=dict(self.actor, id=99)), dict(environments=[])):
            with patch.dict(self.review[0], change), self.assertRaises(ValueError):
                self.step("review", "gate")
        with patch.dict(self.jobs[0], runner_id=self.jobs[1]["runner_id"]), self.assertRaises(ValueError):
            relay.offers(self.manifest, self.read)
        with patch.dict(self.env, can_admins_bypass=True), self.assertRaises(ValueError):
            self.step("review", "gate")
        with patch.dict(self.env, protection_rules=self.env["protection_rules"] + [dict(type="extra")]), self.assertRaises(ValueError):
            self.step("review", "gate")
        self.assertFalse(self.posts)

    def test_isolated_tree(self):
        self.assertEqual(self.git("ls-tree", "-r", "--name-only", self.head).splitlines(),
                         [p.FLOW, "inert_pilot.py"])
        workflow = yaml.load(self.git("show", self.head + ":" + p.FLOW), Loader=yaml.BaseLoader)
        self.assertEqual(workflow["on"], {"push": {"branches": [p.BRANCH]}})
        self.assertEqual(set(workflow["permissions"].values()), {"read"})
        self.assertNotIn("secrets.", str(workflow))
        self.assertEqual([j["environment"] for j in workflow["jobs"].values() if "environment" in j], [p.ENV])
        for job in workflow["jobs"].values():
            self.assertEqual(job["runs-on"], "ubuntu-24.04")
            for step in job["steps"]:
                if "uses" in step:
                    self.assertRegex(step["uses"], r"^actions/[\w-]+@[0-9a-f]{40}$")


if __name__ == "__main__":
    unittest.main()
