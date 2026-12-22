"""Offline-only. Synthetic bytes, ephemeral keys, no APK, Android, approval or Site."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import subprocess
import unittest

import yaml
from cryptography.exceptions import InvalidSignature, InvalidTag
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from os import urandom

from check_single_approval import (TRUSTED_INTENT, PLAN, CANDIDATE, BASE, digest,
                                   fingerprint, encode, require, check_decision)
from check_inert_eu import FIXTURE, PIN, prepare

ROOT = Path(__file__).resolve().parents[2]


def historical_gate(page, phase):
    """Run the actual existing jq predicate without executing shell or querying GitHub."""
    script = (ROOT / "tools/convoy_lean_delivery.sh").read_text()
    block = script.split("checkpoint_steps() {", 1)[1].split("\n}", 1)[0]
    predicate = block.split('jq -e --arg phase "$phase" \'', 1)[1].split("' >/dev/null", 1)[0]
    result = subprocess.run(["jq", "-e", "--arg", "phase", phase, predicate],
                            input=encode(page), capture_output=True, timeout=5)
    require(result.returncode == 0 and result.stdout.strip() == b"true", "checkpoint graph")


def fixture_graph():
    flow = yaml.load((ROOT / ".github/workflows/convoy-beta-delivery.yml").read_text(),
                     Loader=yaml.BaseLoader)
    name, = flow["jobs"]
    steps = [dict(name=s["name"], status="completed",
                  conclusion="skipped" if s.get("id") in ("classify_upgrade", "retry_signed_upgrade")
                  or "Promote validated" in s["name"] else "success")
             for s in flow["jobs"][name]["steps"] if "name" in s]
    return {"jobs": [dict(name=name, status="completed", conclusion="success", steps=steps)]}


class Fixture:
    def __init__(self, path):
        self.path = path
        self.key = Ed25519PrivateKey.generate()
        self.pin = self.key.public_key()
        self.box = AESGCM(AESGCM.generate_key(256))
        self.calls = 0
        self.intent = fingerprint(TRUSTED_INTENT)
        self.header = encode(dict(kind="fixture-only", intent=self.intent,
                                  candidate=digest(CANDIDATE), rollback=digest(BASE)))

    def store(self, stage, data):
        nonce = urandom(12)
        with (self.path / stage).open("xb") as f:
            f.write(nonce + self.box.encrypt(nonce, data, self.header + stage.encode()))

    def recover(self, stage):
        raw = (self.path / stage).read_bytes()
        signed = self.box.decrypt(raw[:12], raw[12:], self.header + stage.encode())
        self.pin.verify(signed[:64], self.header + signed[64:])
        require(signed[64:] == CANDIDATE, "payload")
        return signed

    def sign_once(self, read, data):
        check_decision(TRUSTED_INTENT, PLAN, read, 1000, data)
        with (self.path / "reservation").open("xb") as f:
            f.write(self.header)
        self.calls += 1
        self.store("pre", self.key.sign(self.header + data) + data)
        self.key = None  # recovery uses only the pinned public key and custody key

    def upgrade(self, page, baseline):
        require((self.path / "reservation").read_bytes() == self.header, "reservation")
        historical_gate(page, "signed")
        signed = self.recover("pre")
        require(digest(baseline) == PLAN["base_apk_sha256"] and
                PLAN["version_code"] > PLAN["base_version_code"], "fixture upgrade")
        historical_gate(page, "validated")
        self.store("validated", signed)
        require(self.recover("validated") == signed, "readback")
        return self.handoff(page)

    def handoff(self, page):
        historical_gate(page, "validated")
        signed = self.recover("validated")
        require(signed == self.recover("pre"), "checkpoint mismatch")
        with (self.path / "consumed").open("xb") as f:
            f.write(digest(signed).encode())
        return dict(stage="INERT_CUSTODY_ONLY", intent=self.intent, signed=digest(signed),
                    payload=digest(signed[64:]), rollback=digest(BASE))


class HandoffTest(unittest.TestCase):
    def setUp(self):
        self.tmp = TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.flow = Fixture(Path(self.tmp.name))
        self.page = fixture_graph()
        self.job = self.page["jobs"][0]
        self.data = prepare(FIXTURE, PIN)
        self.read = lambda repo, run: dict(
            context=dict(repository_id=repo, run_id=run, attempt=1, workflow_id=14, actor_id=16,
                         path=".github/workflows/fixture-only.yml", ref="refs/heads/fixture-only",
                         head="c"*40, policy_sha256=digest(b"policy"), protected_jobs=[dict(id=15, env=21)]),
            reviews=[dict(user=dict(id=17, login="fixture-owner", type="User"), state="approved",
                          comment=self.flow.intent, environments=[dict(id=21)])])

    def test_automatic_handoff_once(self):
        self.flow.sign_once(self.read, self.data)
        receipt = self.flow.upgrade(self.page, BASE)
        self.assertEqual(receipt["payload"], PLAN["apk_sha256"])
        self.assertEqual(receipt["signed"], digest(self.flow.recover("pre")))
        with self.assertRaises(FileExistsError):
            self.flow.handoff(self.page)

    def test_failed_upgrade_then_resume(self):
        self.flow.sign_once(self.read, self.data)
        before = self.flow.recover("pre")
        self.job["conclusion"] = "failure"
        with self.assertRaisesRegex(ValueError, "checkpoint graph"):
            self.flow.upgrade(self.page, BASE)
        self.assertFalse((self.flow.path / "validated").exists())
        with self.assertRaises(FileExistsError):
            self.flow.sign_once(self.read, self.data)
        receipt = self.flow.upgrade(fixture_graph(), BASE)
        self.assertEqual(receipt["signed"], digest(before))
        self.assertEqual(self.flow.calls, 1)

    def test_inputs(self):
        with self.assertRaises(ValueError):
            self.flow.sign_once(self.read, self.data + b"!")
        self.assertEqual(self.flow.calls, 0)
        self.flow.sign_once(self.read, self.data)
        with self.assertRaisesRegex(ValueError, "fixture upgrade"):
            self.flow.upgrade(self.page, BASE + b"!")
        self.flow.pin = Ed25519PrivateKey.generate().public_key()
        with self.assertRaises(InvalidSignature):
            self.flow.upgrade(self.page, BASE)

    def test_tamper_and_missing_checkpoint(self):
        self.flow.sign_once(self.read, self.data)
        path = self.flow.path / "pre"
        path.write_bytes(path.read_bytes() + b"!")
        with self.assertRaises(InvalidTag):
            self.flow.upgrade(self.page, BASE)
        path.unlink()
        with self.assertRaises(FileExistsError):
            self.flow.sign_once(self.read, self.data)

    def test_job_graph(self):
        with self.assertRaises(ValueError):
            historical_gate(dict(jobs=[self.job]*2), "validated")
        for step in self.job["steps"]:
            if step["name"].startswith(("Require verified", "Preserve encrypted validated", "Upload plaintext")):
                step["conclusion"] = "skipped"
                with self.assertRaises(ValueError):
                    historical_gate(self.page, "validated")
                step["conclusion"] = "success"


if __name__ == "__main__":
    unittest.main()
