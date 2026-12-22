"""Offline regression harness. Run on a reviewed copy only (Python 3 + PyYAML)."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import yaml


ROOT = Path(__file__).resolve().parents[2]
WORKFLOWS = ROOT / ".github/workflows"
REF = "refs/heads/proposal/lean-one-approval-20261222"
SOURCE = "158e7c266e0ba8b1e30ee7897b4c78b907d7b16f"
SOURCE_REF = "refs/heads/experiment/wifi-direct-offline-lab-20261121"
REPO = "Arduino89/convoy-mesh"
HEAD = "1" * 40


def workflow(name):
    path = WORKFLOWS / f"lean-inert-{name}.yml"
    if not path.exists():
        path = ROOT / "docs/delivery" / (path.name + ".example")
    return yaml.load(path.read_text(), Loader=yaml.BaseLoader)


class ControlTest(unittest.TestCase):
    def setUp(self):
        self.control = workflow("control")
        self.script = self.control["jobs"]["check"]["steps"][0]["run"]
        self.data = (ROOT / "CHANGELOG.md").read_bytes()
        self.event = dict(repository=dict(id=1036940870), sender=dict(id=152981025, type="User"),
                          ref=REF, forced=False, created=False, deleted=False, after=HEAD)
        self.context = dict(GITHUB_REPOSITORY=REPO, GITHUB_REPOSITORY_ID="1036940870",
                            GITHUB_ACTOR="Arduino89", GITHUB_ACTOR_ID="152981025",
                            GITHUB_TRIGGERING_ACTOR="Arduino89", GITHUB_REF=REF,
                            GITHUB_WORKFLOW_REF=f"{REPO}/.github/workflows/lean-inert-probe.yml@{REF}",
                            GITHUB_EVENT_NAME="push", GITHUB_RUN_ATTEMPT="1", GITHUB_RUN_ID="7",
                            GITHUB_SHA=HEAD, GITHUB_WORKFLOW_SHA=HEAD,
                            SOURCE_REF=SOURCE_REF, SOURCE_SHA=SOURCE)

    def evaluate(self, expected, **changes):
        with tempfile.TemporaryDirectory() as tmp:
            event, result = Path(tmp) / "event", Path(tmp) / "output"
            event.write_text(json.dumps(self.event))
            env = dict(self.context, GITHUB_EVENT_PATH=str(event), GITHUB_OUTPUT=str(result))
            env.update(changes)
            with patch.dict(os.environ, env, clear=True), patch.object(
                    subprocess, "check_output", return_value=self.data) as fetch:
                if expected.startswith("DENY"):
                    with self.assertRaisesRegex(SystemExit, expected):
                        exec(self.script, {})
                    self.assertFalse(result.exists())
                else:
                    exec(self.script, {})
                    self.assertEqual(result.read_text(), "decision=" + expected + "\n")
                if expected in ("verified", "DENY bytes"):
                    fetch.assert_called_once()
                    self.assertEqual(fetch.call_args.args[0][-1],
                                     f"https://raw.githubusercontent.com/{REPO}/{SOURCE}/CHANGELOG.md")
                else:
                    fetch.assert_not_called()

    def test_allowed(self):
        self.evaluate("verified")

    def test_actor_and_context(self):
        for key in ("GITHUB_REPOSITORY", "GITHUB_REPOSITORY_ID", "GITHUB_ACTOR",
                    "GITHUB_ACTOR_ID", "GITHUB_TRIGGERING_ACTOR", "GITHUB_WORKFLOW_REF",
                    "GITHUB_REF", "GITHUB_EVENT_NAME", "GITHUB_RUN_ATTEMPT"):
            with self.subTest(key=key):
                self.evaluate("DENY context", **{key: "2"})

    def test_event(self):
        for key, value in dict(repository=dict(id=1), sender=dict(id=152981025, type="Bot"),
                               ref=SOURCE_REF, after="2"*40, forced=True, created=True,
                               deleted=True).items():
            with self.subTest(key=key), patch.dict(self.event, {key: value}):
                self.evaluate("DENY event")
        self.evaluate("DENY event", GITHUB_WORKFLOW_SHA="2"*40)

    def test_source_denied_before_fetch(self):
        self.evaluate("denied-source", SOURCE_REF=REF)
        self.evaluate("denied-source", SOURCE_SHA=HEAD)
        self.evaluate("denied-source", SOURCE_SHA="main")

    def test_substitution(self):
        self.data = bytes([self.data[0] ^ 1]) + self.data[1:]
        self.evaluate("DENY bytes")

    def test_isolation(self):
        self.assertEqual(list(self.control["on"]), ["workflow_call"])
        self.assertEqual(self.control["permissions"], {})
        self.assertEqual(set(self.control["jobs"]), {"check", "consume"})
        for job in self.control["jobs"].values():
            self.assertEqual(job["runs-on"], "ubuntu-24.04")
            self.assertEqual(set(job) - {"needs", "if", "runs-on", "timeout-minutes", "outputs", "steps"}, set())
            self.assertNotIn("uses", job["steps"][0])
            self.assertEqual(len(job["steps"]), 1)
        self.assertNotIn("secrets", str(self.control).lower())
        consume = self.control["jobs"]["consume"]
        self.assertEqual(consume["needs"], "check")
        self.assertEqual(consume["if"], "needs.check.outputs.decision == 'verified'")

    def test_probe(self):
        probe = workflow("probe")
        self.assertEqual(probe["permissions"], {})
        self.assertEqual(probe["on"], {"push": {"branches": [REF.removeprefix("refs/heads/")],
                                               "paths": [".github/workflows/lean-inert-probe.yml"]}})
        self.assertEqual(set(probe["jobs"]), {"allowed", "rejected", "evidence"})
        for name, result in (("allowed", "verified"), ("rejected", "denied-source")):
            job = probe["jobs"][name]
            self.assertEqual(set(job), {"uses", "with"})
            self.assertEqual(job["uses"], "Arduino89/convoy-mesh/.github/workflows/lean-inert-control.yml@76cb1ec4ed7b3cdd34d349f5a5f6bb7e49e56eea")
            self.evaluate(result, **{k.upper(): v for k, v in job["with"].items()})
        evidence = probe["jobs"]["evidence"]
        self.assertEqual(evidence["needs"], ["allowed", "rejected"])
        self.assertEqual(evidence["runs-on"], "ubuntu-24.04")
        self.assertNotIn("environment", evidence)
        self.assertNotIn("secrets", str(probe).lower())
        expected = dict(GOOD="success", BAD="success", VERIFIED="verified", DENIED="denied-source",
                        RECEIPT="inert-7-1", UNEXPECTED="", GITHUB_RUN_ID="7")
        with tempfile.TemporaryDirectory() as tmp:
            for delta in ({}, {"GOOD": "skipped"}, {"BAD": "failure"}, {"RECEIPT": ""},
                          {"DENIED": ""}, {"UNEXPECTED": "inert-7-1"}):
                process = subprocess.run(["bash", "-ec", evidence["steps"][0]["run"]],
                                         env=dict(expected, **delta, GITHUB_STEP_SUMMARY=tmp + "/result"))
                self.assertEqual(process.returncode == 0, not delta)

    def test_inventory(self):
        files = sorted(p for p in WORKFLOWS.glob("*.y*ml") if not p.name.startswith("lean-inert-"))
        self.assertEqual(len(files), 25)
        protected = []
        for path in files:
            obj = yaml.load(path.read_text(), Loader=yaml.BaseLoader)
            self.assertFalse(set(obj["on"]) - {"push", "pull_request", "workflow_dispatch"})
            branches = obj["on"]["push"]["branches"]
            self.assertTrue(all(not set("*?[!").intersection(b) for b in branches))
            self.assertNotIn(REF.removeprefix("refs/heads/"), branches)
            if any(j.get("environment") == "convoy-beta-signing" for j in obj["jobs"].values()):
                protected.append(path.stem)
        print("beta environment:", ", ".join(protected))
        self.assertEqual(len(protected), 19)


if __name__ == "__main__":
    unittest.main()
