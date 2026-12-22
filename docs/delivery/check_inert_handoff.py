"""Offline-only. Synthetic bytes, ephemeral keys, no APK, Android, approval or Site."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import multiprocessing
import subprocess
import unittest

import yaml
import inert_pilot as pilot
from cryptography.exceptions import InvalidSignature, InvalidTag
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey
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


def fixture_read(repo, run):
    return dict(
        context=dict(repository_id=repo, run_id=run, attempt=1, workflow_id=14, actor_id=16,
                         path=".github/workflows/fixture-only.yml", ref="refs/heads/fixture-only",
                         head="c"*40, policy_sha256=digest(b"policy"), protected_jobs=[dict(id=15, env=21)]),
        reviews=[dict(user=dict(id=17, login="fixture-owner", type="User"), state="approved",
                          comment=fingerprint(TRUSTED_INTENT), environments=[dict(id=21)])])


class Fixture:
    def __init__(self, path, read, clock, *, registry, role="left", recovery=None):
        self.read = read
        self.clock = clock
        self.path = path
        if recovery is None:
            self.key = Ed25519PrivateKey.generate()
            self.pin = self.key.public_key()
            self.transport = AESGCM.generate_key(256)
        else:
            public, self.transport = recovery
            self.key = None
            self.pin = Ed25519PublicKey.from_public_bytes(public)
        self.box = AESGCM(self.transport)
        self.registry = registry
        self.role = role
        self.calls = 0
        self.intent = fingerprint(TRUSTED_INTENT)
        self.header = encode(dict(kind="fixture-only", intent=self.intent,
                                  candidate=digest(CANDIDATE), rollback=digest(BASE)))

    def claim(self):
        return pilot.claim(self.intent, run=PLAN["delivery_run"], attempt=PLAN["delivery_attempt"],
                           job=PLAN["delivery_job"] + pilot.ROLES.index(self.role),
                           actor=pilot.OWNER, ref="refs/heads/" + pilot.BRANCH, role=self.role,
                           public=self.pin.public_bytes_raw())

    def observe(self):
        return self.registry.get(pilot.LOCK)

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

    def sign_once(self, data):
        check_decision(TRUSTED_INTENT, PLAN, self.read, self.clock(), data)
        with (self.path / "reservation").open("xb") as f:
            f.write(self.header)
        require(self.key is not None, "no signer")
        # Test double for an exclusive remote create. Never infer ownership from a response.
        key, self.key = self.key, None
        proposed = self.claim()
        self.registry.setdefault(pilot.LOCK, proposed)
        signature = pilot.sign_reserved(key, self.header + data, proposed, self.observe)
        self.calls += 1
        self.store("pre", signature + data)

    def validate(self, page, baseline):
        require((self.path / "reservation").read_bytes() == self.header, "reservation")
        pilot.require_winner(self.claim(), self.observe)
        historical_gate(page, "signed")
        signed = self.recover("pre")
        require(digest(baseline) == PLAN["base_apk_sha256"] and
                PLAN["version_code"] > PLAN["base_version_code"], "fixture upgrade")
        historical_gate(page, "validated")
        check_decision(TRUSTED_INTENT, PLAN, self.read, self.clock(), signed[64:])
        self.store("validated", signed)
        require(self.recover("validated") == signed, "readback")

    def upgrade(self, page, baseline):
        require(digest(baseline) == PLAN["base_apk_sha256"], "fixture upgrade")
        if self.started():
            return self.reconcile(page)
        if not (self.path / "validated").exists():
            self.validate(page, baseline)
        return self.handoff(page)

    def started(self):
        return any((self.path / name).exists() for name in ("consuming", "consumed"))

    def verified_receipt(self, page):
        require((self.path / "reservation").read_bytes() == self.header, "reservation")
        pilot.require_winner(self.claim(), self.observe)
        historical_gate(page, "signed")
        historical_gate(page, "validated")
        signed = self.recover("validated")
        require(signed == self.recover("pre"), "checkpoint mismatch")
        return dict(stage="INERT_CUSTODY_ONLY", intent=self.intent, signed=digest(signed),
                    payload=digest(signed[64:]), rollback=digest(BASE),
                    custody=digest((self.path / "validated").read_bytes()),
                    signer=self.pin.public_bytes_raw().hex(), claim=digest(self.claim()))

    def reconcile(self, page):
        """Read-only even after expiry. Incomplete or ambiguous state grants no retry."""
        expected = self.verified_receipt(page)
        require((self.path / "consuming").read_bytes() == self.header, "uncertain effect")
        require((self.path / "consumed").read_bytes() == encode(expected), "unverified receipt")
        return expected

    def handoff(self, page, barrier=None):
        if self.started():
            return self.reconcile(page)
        receipt = self.verified_receipt(page)
        if barrier is not None:
            barrier.wait(timeout=10)
        check_decision(TRUSTED_INTENT, PLAN, self.read, self.clock(), CANDIDATE)
        # Once this exclusive marker exists a crash can only be reconciled, never replayed.
        with (self.path / "consuming").open("xb") as f:
            f.write(self.header)
        with (self.path / "consumed").open("xb") as f:
            f.write(encode(receipt))
        return self.reconcile(page)


def resume_worker(path, recovery, barrier, result, registry):
    # Spawned interpreter receives only temporary custody material and a public pin.
    flow = Fixture(path, fixture_read, lambda: 1100, registry=registry, recovery=recovery)
    require(flow.key is None, "unexpected signer")
    if barrier is None:
        receipt = flow.upgrade(fixture_graph(), BASE)
    else:
        try:
            receipt = flow.handoff(fixture_graph(), barrier)
        except FileExistsError:
            receipt = {"stage": "ALREADY_CONSUMED"}
    result.put((receipt, flow.calls))


def competing_worker(folder, registry, role, start, outcomes):
    flow = Fixture(folder, fixture_read, lambda: 1000, registry=registry, role=role)
    start.wait(timeout=10)
    try:
        flow.sign_once(CANDIDATE)
        flow.recover("pre")
        status = "signed"
    except ValueError as exc:
        status = str(exc)
    outcomes.put((flow.calls, status, flow.claim()))


class HandoffTest(unittest.TestCase):
    def setUp(self):
        self.tmp = TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.flow = Fixture(Path(self.tmp.name), fixture_read, lambda: 1000, registry={})
        self.page = fixture_graph()
        self.job = self.page["jobs"][0]
        self.data = prepare(FIXTURE, PIN)

    def test_processes_independent_disks_single_winner(self):
        ctx = multiprocessing.get_context("spawn")
        with ctx.Manager() as server:
            # One independent process supplies atomic setdefault via IPC. Only the
            # server owns storage. No common signer path, key, or filesystem lock.
            registry = server.dict()
            start = ctx.Barrier(2)
            outcomes = ctx.Queue()
            workers = []
            for role in pilot.ROLES:
                folder = self.flow.path / role
                folder.mkdir()
                workers.append(ctx.Process(target=competing_worker,
                                           args=(folder, registry, role, start, outcomes)))
            try:
                for worker in workers:
                    worker.start()
                for worker in workers:
                    worker.join(15)
                    self.assertEqual(worker.exitcode, 0)
                rows = [outcomes.get(timeout=3) for _ in workers]
                self.assertCountEqual([(n, status) for n, status, _ in rows],
                                      [(1, "signed"), (0, "not confirmed reservation owner")])
                self.assertEqual([c for n, _, c in rows if n], [registry[pilot.LOCK]])
                self.assertEqual(len(list(self.flow.path.glob("*/pre"))), 1)
            finally:
                for worker in workers:
                    if worker.is_alive():
                        worker.terminate()
                        worker.join()
                outcomes.close()

    def test_foreign_or_unconfirmed_grant(self):
        expected = self.flow.claim()
        for delta in (dict(run=21), dict(attempt=2), dict(job=19), dict(ref="elsewhere"),
                      dict(actor=1), dict(role="right"), dict(intent="0"*64), dict(public="f"*64)):
            other = encode(dict(json.loads(expected), **delta))
            with self.subTest(delta=delta), self.assertRaises(ValueError):
                pilot.sign_reserved(self.flow.key, CANDIDATE, expected, lambda: other)
        for record in (None, b"", expected + b" "):
            with self.assertRaises(ValueError):
                pilot.sign_reserved(self.flow.key, CANDIDATE, expected, lambda: record)
        with self.assertRaisesRegex(ValueError, "worker key"):
            pilot.sign_reserved(Ed25519PrivateKey.generate(), CANDIDATE, expected, lambda: expected)

    def test_claim_survives_uncertain_signature(self):
        from unittest.mock import patch
        with patch.object(self.flow, "store", side_effect=OSError("lost pre checkpoint")):
            with self.assertRaises(OSError):
                self.flow.sign_once(self.data)
        self.assertEqual(self.flow.calls, 1)
        with TemporaryDirectory() as fresh:
            other = Fixture(Path(fresh), fixture_read, lambda: 1000, registry=self.flow.registry)
            with self.assertRaisesRegex(ValueError, "not confirmed"):
                other.sign_once(self.data)
            self.assertEqual(other.calls, 0)
            self.assertFalse((other.path / "pre").exists())

    def test_automatic_handoff_once(self):
        self.flow.sign_once(self.data)
        receipt = self.flow.upgrade(self.page, BASE)
        self.assertEqual(receipt["payload"], PLAN["apk_sha256"])
        self.assertEqual(receipt["signed"], digest(self.flow.recover("pre")))
        self.assertEqual(self.flow.handoff(self.page), receipt)

    def snapshot(self):
        return {p.name: (p.stat().st_ino, p.stat().st_mtime_ns, p.read_bytes())
                for p in self.flow.path.iterdir()}

    def test_validated_restart_then_lost_reply(self):
        self.flow.sign_once(self.data)
        self.flow.validate(self.page, BASE)
        before = self.snapshot()
        result = self.flow.upgrade(self.page, BASE)
        after = self.snapshot()
        self.assertEqual(before, {k: after[k] for k in before})
        self.assertEqual(self.flow.upgrade(self.page, BASE), result)
        self.assertEqual(self.flow.handoff(self.page), result)
        self.assertEqual(self.flow.reconcile(self.page), result)
        self.assertEqual(after, self.snapshot())
        self.assertEqual(self.flow.calls, 1)
        with self.assertRaises(ValueError):
            self.flow.upgrade(self.page, b"wrong baseline")

    def test_uncertain_consumption_no_retry(self):
        self.flow.sign_once(self.data)
        self.flow.upgrade(self.page, BASE)
        consumed = self.flow.path / "consumed"
        for state in (b"", b"{}", None):
            if state is None:
                consumed.unlink()
            else:
                consumed.write_bytes(state)
            before = self.snapshot()
            with self.assertRaises((ValueError, FileNotFoundError)):
                self.flow.upgrade(self.page, BASE)
            self.assertEqual(before, self.snapshot())

    def test_validated_checkpoint_never_repaired_by_overwrite(self):
        self.flow.sign_once(self.data)
        self.flow.validate(self.page, BASE)
        validated = self.flow.path / "validated"
        validated.write_bytes((self.flow.path / "pre").read_bytes())
        before = self.snapshot()
        with self.assertRaises(InvalidTag):
            self.flow.upgrade(self.page, BASE)
        self.assertEqual(before, self.snapshot())

    def test_failed_upgrade_then_resume(self):
        self.flow.sign_once(self.data)
        before = self.flow.recover("pre")
        self.job["conclusion"] = "failure"
        with self.assertRaisesRegex(ValueError, "checkpoint graph"):
            self.flow.upgrade(self.page, BASE)
        self.assertFalse((self.flow.path / "validated").exists())
        with self.assertRaises(FileExistsError):
            self.flow.sign_once(self.data)
        receipt = self.flow.upgrade(fixture_graph(), BASE)
        self.assertEqual(receipt["signed"], digest(before))
        self.assertEqual(self.flow.calls, 1)

    def restart(self, count):
        ctx = multiprocessing.get_context("spawn")
        result = ctx.Queue()
        barrier = ctx.Barrier(count) if count > 1 else None
        recovery = (self.flow.pin.public_bytes_raw(), self.flow.transport)
        workers = [ctx.Process(target=resume_worker,
                               args=(self.flow.path, recovery, barrier, result, self.flow.registry)) for _ in range(count)]
        try:
            for worker in workers:
                worker.start()
            for worker in workers:
                worker.join(20)
                self.assertEqual(worker.exitcode, 0)
            outcomes = [result.get(timeout=3) for _ in workers]
            self.assertEqual(sum(calls for _, calls in outcomes), 0)
            return [receipt for receipt, _ in outcomes]
        finally:
            for worker in workers:
                if worker.is_alive():
                    worker.terminate()
                    worker.join()
            result.close()

    def test_new_process_without_signer(self):
        self.flow.sign_once(self.data)
        self.job["conclusion"] = "failure"
        with self.assertRaises(ValueError):
            self.flow.validate(self.page, BASE)
        before = digest(self.flow.recover("pre"))
        recovered, = self.restart(1)
        self.assertEqual(recovered["signed"], before)
        self.assertEqual(self.flow.calls, 1)

    def test_two_processes_one_consumption(self):
        self.flow.sign_once(self.data)
        self.flow.validate(self.page, BASE)
        receipts = self.restart(2)
        self.assertCountEqual([row["stage"] for row in receipts],
                              ["ALREADY_CONSUMED", "INERT_CUSTODY_ONLY"])
        winner, = [r for r in receipts if r["stage"] == "INERT_CUSTODY_ONLY"]
        self.assertEqual((self.flow.path / "consumed").read_bytes(), encode(winner))
        self.assertEqual(self.flow.handoff(self.page), winner)

    def test_handoff_rechecks_reservation_and_combined_graph(self):
        self.flow.sign_once(self.data)
        self.flow.validate(self.page, BASE)
        step, = [s for s in self.job["steps"] if s["name"].startswith("Sign exact")]
        step["conclusion"] = "skipped"
        historical_gate(self.page, "validated")  # legal for the historical upgrade-only path
        with self.assertRaisesRegex(ValueError, "checkpoint graph"):
            self.flow.handoff(self.page)
        (self.flow.path / "reservation").write_bytes(b"other")
        with self.assertRaisesRegex(ValueError, "reservation"):
            self.flow.handoff(fixture_graph())
        self.assertFalse((self.flow.path / "consumed").exists())

    def test_post_signature_expiry(self):
        self.flow.sign_once(self.data)
        self.flow.clock = lambda: PLAN["expires_at"]
        with self.assertRaisesRegex(ValueError, "expired"):
            self.flow.validate(self.page, BASE)
        self.assertFalse((self.flow.path / "validated").exists())

    def test_post_validation_revocation(self):
        self.flow.sign_once(self.data)
        self.flow.validate(self.page, BASE)
        self.flow.read = lambda repo, run: dict(fixture_read(repo, run), reviews=[])
        with self.assertRaisesRegex(ValueError, "review"):
            self.flow.handoff(self.page)
        self.assertFalse((self.flow.path / "consumed").exists())
        self.assertEqual(self.flow.calls, 1)

    def test_inputs(self):
        with self.assertRaises(ValueError):
            self.flow.sign_once(self.data + b"!")
        self.assertEqual(self.flow.calls, 0)
        self.flow.sign_once(self.data)
        with self.assertRaisesRegex(ValueError, "fixture upgrade"):
            self.flow.upgrade(self.page, BASE + b"!")
        self.flow.pin = Ed25519PrivateKey.generate().public_key()
        with self.assertRaises(InvalidSignature):
            self.flow.recover("pre")
        with self.assertRaisesRegex(ValueError, "not confirmed reservation owner"):
            self.flow.upgrade(self.page, BASE)

    def test_tamper_and_missing_checkpoint(self):
        self.flow.sign_once(self.data)
        path = self.flow.path / "pre"
        path.write_bytes(path.read_bytes() + b"!")
        with self.assertRaises(InvalidTag):
            self.flow.upgrade(self.page, BASE)
        path.unlink()
        with self.assertRaises(FileExistsError):
            self.flow.sign_once(self.data)

    def test_private_boundary_offline(self):
        # The existing in-memory opener has no network fallback. No Site capability here.
        from check_site_readback import ORIGIN, Readback, live_reader, verify
        self.flow.sign_once(self.data)
        checkpoint = self.flow.upgrade(self.page, BASE)
        transport = Readback()
        transport.files, transport.public = {}, set()
        for v, prefix, content in ((701, "beta701/", BASE), (702, "", self.flow.recover("validated"))):
            receipt = dict(version_code=v, package=PLAN["package"], certificate_sha256="fixture",
                           apk_bytes=len(content), apk_sha256=digest(content))
            if v == 702:
                receipt.update(stage="validated_distributable", upgrade_verified=True,
                               distributable=True, base_version_code=701, base_apk_sha256=checkpoint["rollback"])
                expected = dict(receipt, apk_sha256=checkpoint["signed"])
            files = transport.files
            files[prefix+"receipt.json"] = encode(receipt)
            files[prefix+"index.html"] = (
                f"{digest(content)} Convoy-Outdoor-Beta-{v}.apk /beta701/index.html").encode()
            files[prefix+"download.js"] = (
                f"{digest(content)} {len(content)} fetch('beta{v}-1-1/part-' + i)").encode()
            files[f"beta{v}-1-1/part-00"] = content
        files[""] = files["index.html"]
        read = live_reader("fixture", transport)
        self.assertIn(checkpoint["signed"].encode(), read(""))
        self.assertEqual(verify(expected, read), {701: 1, 702: 1})
        for path in files:
            transport.public = {ORIGIN + "/" + path}
            with self.subTest(path=path), self.assertRaisesRegex(ValueError, "Anonymous"):
                read("") if not path else verify(expected, read)
        transport.public.clear()
        for v in (701, 702):
            path = f"beta{v}-1-1/part-00"
            saved = files[path]
            files[path] = bytes([saved[0] ^ 1]) + saved[1:]
            with self.assertRaisesRegex(ValueError, "digest"):
                verify(expected, read)
            files[path] = saved
        self.assertEqual(self.flow.calls, 1)
        self.assertEqual(checkpoint["stage"], "INERT_CUSTODY_ONLY")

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
