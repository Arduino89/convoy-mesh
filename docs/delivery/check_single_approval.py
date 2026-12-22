"""Offline design checks only. No approval, credential, network or release path."""
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
import os
import re
import subprocess
from tempfile import TemporaryDirectory
from threading import Barrier
import unittest

from check_inert_eu import FIXTURE, PIN, RESULT as EU_RESULT, prepare


def digest(data):
    return sha256(data).hexdigest()


def encode(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("ascii")


# Synthetic, flat, closed subset. No real repository, signer, principal or site.
PLAN = dict(schema="fixture-v2", repository_id=101, package="org.example.fixture",
            version_code=702, version_name="fixture", base_version_code=701,
            profile="private-p9-eu-330212", cloud_mode="p9-eu-330212",
            source_sha="a" * 40, candidate_head="b" * 40, delivery_head="c" * 40,
            candidate_run=10, candidate_attempt=2, candidate_job=11, artifact_id=12,
            candidate_workflow_id=13, delivery_workflow_id=14, delivery_job=15,
            control_ref="refs/heads/fixture-only", initiator_id=16, reviewer_id=17,
            delivery_run=20, delivery_attempt=1, environment_id=21, issued_at=900,
            operation="sign-upgrade-private", site_id="fixture-site",
            origin="https://outdoor.invalid", mode="custom", audience_revision=5,
            previous_version="v8", previous_head="d" * 40, expires_at=2000)
for label in ("policy", "workflow", "actions", "zip", "cms", "apk", "payload",
              "owner_cert", "recipient", "base_apk", "base_receipt", "audience"):
    PLAN[label + "_sha256"] = digest(label.encode())


# Separate fixture pins. Do not populate them from the submitted records.
PLAN["apk_sha256"] = EU_RESULT
TRUSTED_INTENT = encode(PLAN)
CANDIDATE = b"INERT-CANDIDATE-NO-APK\nprivate-p9-eu-330212\nphc_synthetic_fixture_only_330212"
SIGNED = b"signed-fixture"
BASE = b"base_apk"
CUSTODY = b"fixture-custody"
STAGE_HEAD = "e" * 40


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def fingerprint(raw):
    require(type(raw) is bytes and len(raw) <= 8192, "intent bytes")
    obj = json.loads(raw)
    # Byte equality also rejects duplicate keys, alternate escapes and extra whitespace.
    require(type(obj) is dict and encode(obj) == raw and obj.keys() == PLAN.keys(), "schema")
    for key, example in PLAN.items():
        field = obj[key]
        require(type(field) is type(example), "type")
        if type(field) is int:
            require(0 < field < 2**53, "range")
        elif key.endswith("_sha256"):
            require(re.fullmatch("[0-9a-f]{64}", field), "digest")
        elif key.endswith(("_head", "_sha")):
            require(re.fullmatch("[0-9a-f]{40}", field), "commit")
        else:
            require(field.isascii() and field.isprintable() and field, "string")
    return digest(b"fixture-intent-v2\0" + raw)


def check_observations(raw, observed, now):
    """Compare with independent observations. This cannot establish human intent."""
    require(fingerprint(raw) == fingerprint(encode(observed)), "drift")
    require(type(now) is int and observed["issued_at"] <= now, "not yet valid")
    require(observed["delivery_attempt"] == 1, "rerun")
    require(now < observed["expires_at"], "expired")
    require(observed["base_version_code"] < observed["version_code"], "rollback")
    for key in ("operation", "profile", "cloud_mode", "mode", "site_id", "origin"):
        require(observed[key] == PLAN[key], "fixture policy")
    require(raw == TRUSTED_INTENT, "fixture authority")


def check_decision(raw, observed, read_evidence, now, candidate):
    """Two independent reads of normalized *fixture* records. Never issues an approval."""
    check_observations(raw, observed, now)
    require(observed["initiator_id"] != observed["reviewer_id"], "self-review")
    expected = dict(user=dict(id=observed["reviewer_id"], login="fixture-owner", type="User"),
                    state="approved", comment=fingerprint(raw),
                    environments=[dict(id=observed["environment_id"])])
    # Resolve the source of the reviews from the pinned run. Attempts and the protected
    # job come from independent run metadata, not from fields invented on an approval.
    key = (observed["repository_id"], observed["delivery_run"])
    context = dict(repository_id=key[0], run_id=key[1], attempt=observed["delivery_attempt"],
                   path=".github/workflows/fixture-only.yml", ref=observed["control_ref"],
                   workflow_id=observed["delivery_workflow_id"], head=observed["delivery_head"],
                   actor_id=observed["initiator_id"], policy_sha256=observed["policy_sha256"],
                   protected_jobs=[dict(id=observed["delivery_job"], env=observed["environment_id"])])
    for phase in ("preflight", "before-use"):
        if phase == "before-use":
            require(type(candidate) is bytes and digest(candidate) == observed["apk_sha256"],
                    "candidate bytes")
        evidence = read_evidence(*key)
        require(type(evidence) is dict and set(evidence) == {"context", "reviews"}, "missing evidence")
        require(encode(evidence["context"]) == encode(context), "run context")
        require(type(evidence["reviews"]) is list and encode(evidence["reviews"]) == encode([expected]),
                "review")


def closed(record, fields):
    require(type(record) is dict and record.keys() == set(fields), "record schema")
    for key, value in record.items():
        if key.endswith("_sha256") or key == "intent":
            require(type(value) is str and re.fullmatch("[0-9a-f]{64}", value), "record digest")
        if key in ("source_sha", "commit", "previous_head"):
            require(type(value) is str and re.fullmatch("[0-9a-f]{40}", value), "record commit")


BIND = ("version_code", "source_sha", "package", "profile", "payload_sha256", "owner_cert_sha256",
        "base_version_code", "base_apk_sha256", "delivery_run", "delivery_job", "delivery_attempt")
FLAGS = ("upgrade_verified", "downgrade_rejected", "upgrade_egress_denied", "distributable")
AUDIENCE = ("site_id", "origin", "mode", "audience_revision", "audience_sha256")


def check_chain(plan, receipt, ciphertext, staged, version, deployment, audience, signed, rollback):
    """Check joins between technical records, including independent rollback identity."""
    require(encode(plan) == TRUSTED_INTENT, "fixture authority")
    closed(receipt, BIND + FLAGS + ("stage", "upgrade_api", "intent", "apk_sha256", "ciphertext_sha256"))
    closed(staged, ("receipt_sha256", "commit", "previous_head", "apk_sha256", "base_apk_sha256"))
    closed(version, ("commit", "id", "site_id"))
    closed(deployment, ("version_id", "site_id", "status"))
    closed(audience, AUDIENCE)
    require(receipt["stage"] == "validated_distributable", "unvalidated")
    for flag in FLAGS:
        require(receipt[flag] is True, flag)
    require(type(receipt["upgrade_api"]) is int and receipt["upgrade_api"] == 35, "wrong API")
    require(receipt["intent"] == fingerprint(encode(plan)), "different plan")
    for key in BIND:
        require(encode(receipt[key]) == encode(plan[key]), key)
    require(type(signed) is bytes and signed == SIGNED and digest(signed) == receipt["apk_sha256"],
            "signed bytes")
    require(type(rollback) is bytes and rollback == BASE and digest(rollback) ==
            staged["base_apk_sha256"] == plan["base_apk_sha256"], "rollback bytes")
    require(type(ciphertext) is bytes and ciphertext == CUSTODY, "custody bytes")
    require(digest(ciphertext) == receipt["ciphertext_sha256"], "changed custody")
    require(staged["receipt_sha256"] == digest(encode(receipt)), "mixed receipt")
    require(staged["previous_head"] == plan["previous_head"], "concurrent promotion")
    require(staged["apk_sha256"] == receipt["apk_sha256"], "different signed APK")
    require(version["commit"] == staged["commit"] == STAGE_HEAD, "source mismatch")
    require(version["site_id"] == deployment["site_id"] == plan["site_id"], "site mismatch")
    require(deployment["version_id"] == version["id"] == "v9", "version mismatch")
    require(deployment["status"] == "succeeded", "deployment incomplete")
    for key in AUDIENCE:
        require(encode(audience[key]) == encode(plan[key]), "audience changed")


class Binding(unittest.TestCase):
    def test_every_field_is_bound(self):
        raw = encode(PLAN)
        check_observations(raw, PLAN, 1000)
        for key, value in PLAN.items():
            alt = value + 1 if type(value) is int else ("1" if value[0] == "0" else "0") + value[1:]
            with self.subTest(field=key), self.assertRaisesRegex(ValueError, "drift"):
                check_observations(raw, {**PLAN, key: alt}, 1000)

    def test_ambiguous_documents(self):
        raw = encode(PLAN)
        for bad in (b'{"delivery_attempt":1,' + raw[1:], raw + b" ", b"{}",
                    encode(dict(PLAN, extra=5)), encode(dict(PLAN, artifact_id=-1)),
                    encode(dict(PLAN, delivery_attempt=True)), encode(dict(PLAN, delivery_run=20.0)),
                    encode(dict(PLAN, payload_sha256="ABC")), encode(dict(PLAN, source_sha="abc"))):
            with self.subTest(raw=bad[:25]), self.assertRaises(ValueError):
                fingerprint(bad)

    def test_even_matching_records_can_be_unsafe(self):
        for delta in (dict(delivery_attempt=2), dict(expires_at=1000),
                      dict(base_version_code=702), dict(mode="public"),
                      dict(mode="owner_only"), dict(cloud_mode="cloud-off"),
                      dict(origin="https://other.invalid"), dict(site_id="other")):
            plan = {**PLAN, **delta}
            with self.subTest(delta=delta), self.assertRaises(ValueError):
                check_observations(encode(plan), plan, 1000)


class Decision(unittest.TestCase):
    def setUp(self):
        self.review = dict(user=dict(id=17, login="fixture-owner", type="User"), state="approved",
                           comment=fingerprint(TRUSTED_INTENT), environments=[dict(id=21)])
        self.context = dict(repository_id=101, run_id=20, attempt=1, workflow_id=14, actor_id=16,
                            path=".github/workflows/fixture-only.yml", ref="refs/heads/fixture-only",
                            head="c"*40, policy_sha256=digest(b"policy"),
                            protected_jobs=[dict(id=15, env=21)])
        self.snapshot = dict(context=self.context, reviews=[self.review])

    def evaluate(self, first, second, candidate=CANDIDATE):
        snapshots = iter([first, second])
        def read(repo, run):
            self.assertEqual((repo, run), (101, 20))
            return next(snapshots)
        check_decision(TRUSTED_INTENT, PLAN, read, 1000, candidate)
        self.assertEqual(list(snapshots), [])

    def test_exact_review(self):
        self.evaluate(self.snapshot, self.snapshot, prepare(FIXTURE, PIN))
        with self.assertRaisesRegex(ValueError, "candidate bytes"):
            self.evaluate(self.snapshot, self.snapshot, CANDIDATE+b"!")

    def test_wrong_or_withdrawn_review_at_either_read(self):
        review = self.review
        changes = (dict(comment=""), dict(comment="0"*64), dict(comment=review["comment"]+" "),
                   dict(state="rejected"), dict(user=dict(review["user"], type="Bot")),
                   dict(user=dict(review["user"], login="other")), dict(user=dict(review["user"], id=16)),
                   dict(environments=[dict(id=22)]), dict(environments=[dict(id=21), dict(id=22)]))
        for reviews in [[], [review, review]] + [[dict(review, **d)] for d in changes]:
            bad = dict(self.snapshot, reviews=reviews)
            for pair in ((bad, self.snapshot), (self.snapshot, bad)):
                with self.subTest(reviews=reviews), self.assertRaisesRegex(ValueError, "review"):
                    self.evaluate(*pair)

    def test_detached_review_or_context_drift(self):
        for delta in (dict(run_id=30), dict(repository_id=102), dict(attempt=2),
                      dict(workflow_id=15), dict(actor_id=17), dict(head="f"*40),
                      dict(path="other"), dict(ref="other"), dict(policy_sha256="0"*64),
                      dict(protected_jobs=[]), dict(protected_jobs=[dict(id=15, env=22)]),
                      dict(protected_jobs=self.context["protected_jobs"]*2)):
            bad = dict(self.snapshot, context=dict(self.context, **delta))
            for pair in ((bad, bad), (self.snapshot, bad)):
                with self.subTest(delta=delta), self.assertRaisesRegex(ValueError, "run context"):
                    self.evaluate(*pair)
        with self.assertRaisesRegex(ValueError, "missing evidence"):
            self.evaluate(self.snapshot, None)

    def test_coordinated_intent_drift(self):
        for key in ("delivery_attempt", "candidate_attempt", "candidate_workflow_id", "delivery_job",
                    "delivery_run", "artifact_id", "audience_revision", "reviewer_id"):
            altered = dict(PLAN, **{key: PLAN[key]+1})
            with self.subTest(key=key), self.assertRaises(ValueError):
                check_observations(encode(altered), altered, 1000)
        for now in (899, 2000, True):
            with self.assertRaises(ValueError):
                check_observations(TRUSTED_INTENT, PLAN, now)


class Chain(unittest.TestCase):
    def setUp(self):
        self.cms, self.signed, self.rollback = CUSTODY, SIGNED, BASE
        self.receipt = {k: PLAN[k] for k in BIND}
        self.receipt.update(stage="validated_distributable", upgrade_verified=True, upgrade_api=35,
                            downgrade_rejected=True, upgrade_egress_denied=True, distributable=True,
                            apk_sha256=digest(b"signed-fixture"), intent=fingerprint(encode(PLAN)),
                            ciphertext_sha256=digest(self.cms))
        self.staged = dict(receipt_sha256=digest(encode(self.receipt)), commit="e" * 40,
                           previous_head=PLAN["previous_head"], apk_sha256=self.receipt["apk_sha256"],
                           base_apk_sha256=PLAN["base_apk_sha256"])
        self.version = dict(commit="e" * 40, id="v9", site_id=PLAN["site_id"])
        self.deploy = dict(version_id="v9", site_id=PLAN["site_id"], status="succeeded")
        self.audience = {k: PLAN[k] for k in ("site_id", "origin", "mode", "audience_revision",
                                              "audience_sha256")}

    def check(self):
        check_chain(PLAN, self.receipt, self.cms, self.staged, self.version, self.deploy, self.audience,
                    self.signed, self.rollback)

    def test_jarvis_malformed_apk(self):
        self.staged["apk_sha256"] = self.receipt["apk_sha256"] = "not-a-sha"
        self.staged["receipt_sha256"] = digest(encode(self.receipt))
        with self.assertRaisesRegex(ValueError, "record digest"):
            self.check()

    def test_jarvis_malformed_commit(self):
        self.staged["commit"] = self.version["commit"] = "not-a-commit"
        with self.assertRaisesRegex(ValueError, "record commit"):
            self.check()

    def test_coordinated_fakes(self):
        for kind in ("apk", "cms", "head", "version", "rollback", "rollback-record", "run"):
            with self.subTest(kind=kind):
                self.setUp()
                if kind == "apk":
                    self.signed = b"swapped"
                    self.receipt["apk_sha256"] = self.staged["apk_sha256"] = digest(self.signed)
                elif kind == "cms":
                    self.cms = b"swapped"
                    self.receipt["ciphertext_sha256"] = digest(self.cms)
                elif kind == "head":
                    self.staged["commit"] = self.version["commit"] = "1" * 40
                elif kind == "version":
                    self.version["id"] = self.deploy["version_id"] = "v10"
                elif kind == "rollback":
                    self.rollback = b"other"
                    self.staged["base_apk_sha256"] = self.receipt["base_apk_sha256"] = digest(self.rollback)
                elif kind == "rollback-record":
                    self.staged["base_apk_sha256"] = "0" * 64
                else:
                    self.receipt["delivery_run"] = 20.0
                self.staged["receipt_sha256"] = digest(encode(self.receipt))
                with self.assertRaises(ValueError):
                    self.check()

    def test_closed_records(self):
        for record in (self.receipt, self.staged, self.version, self.deploy, self.audience):
            record["extra"] = "not permitted"
            with self.assertRaisesRegex(ValueError, "record schema"):
                self.check()
            del record["extra"]

    def test_consistent_technical_records(self):
        self.check()  # No HTTP result or authorization follows from this check.

    def test_missing_or_changed_evidence(self):
        for record in (self.receipt, self.staged, self.version, self.deploy, self.audience):
            for key, original in list(record.items()):
                for change in ("missing", "different"):
                    with self.subTest(key=key, change=change):
                        try:
                            if change == "missing":
                                del record[key]
                            else:
                                record[key] = 1 if original is True else "other"
                            with self.assertRaises((KeyError, ValueError)):
                                self.check()
                        finally:
                            record[key] = original

    def test_changed_binary_evidence(self):
        for field in ("signed", "rollback"):
            with self.subTest(field=field):
                self.setUp()
                setattr(self, field, getattr(self, field) + b"!")
                with self.assertRaisesRegex(ValueError, "bytes"):
                    self.check()

    def test_changed_custody_bytes(self):
        self.cms += b"!"
        with self.assertRaisesRegex(ValueError, "custody"):
            self.check()

    def test_self_consistent_unvalidated_receipt(self):
        self.receipt.update(stage="signed_unvalidated", distributable=False, upgrade_verified=False)
        self.staged["receipt_sha256"] = digest(encode(self.receipt))
        with self.assertRaisesRegex(ValueError, "unvalidated"):
            self.check()

    def test_same_revision_different_grants(self):
        self.audience["audience_sha256"] = digest(b"changed grants")
        with self.assertRaisesRegex(ValueError, "audience changed"):
            self.check()


class Once(unittest.TestCase):
    def test_competing_claims_and_late_replay(self):
        # A local bare repo only. No inherited Git directory, config, hooks or remote.
        with TemporaryDirectory() as root:
            def git(*args, data=b"", check=True):
                return subprocess.run(["git", *args], input=data, capture_output=True,
                                      cwd=root, check=check, timeout=10,
                                      env={"PATH": os.environ["PATH"], "HOME": root,
                                           "GIT_CONFIG_NOSYSTEM": "1"})

            git("init", "--bare", "--template=")
            slot = "refs/tags/fixture/{repository_id}/{package}/{version_code}/sign".format(**PLAN)
            values = [git("hash-object", "-w", "--stdin", data=encode(plan)).stdout.strip()
                      for plan in (PLAN, dict(PLAN, delivery_run=30, source_sha="f" * 40))]
            barrier = Barrier(2)

            def create(value, wait=False):
                if wait:
                    barrier.wait(timeout=5)
                cmd = b"create " + slot.encode() + b" " + value + b"\n"
                return git("update-ref", "--stdin", data=cmd, check=False).returncode

            with ThreadPoolExecutor(max_workers=2) as pool:
                results = list(pool.map(create, values, (True, True)))
            self.assertEqual(results.count(0), 1)
            winner = values[results.index(0)]
            for value in values:
                self.assertNotEqual(create(value), 0)
            self.assertEqual(git("rev-parse", slot).stdout.strip(), winner)


if __name__ == "__main__":
    unittest.main()
