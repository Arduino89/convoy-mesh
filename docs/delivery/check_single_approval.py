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


def digest(data):
    return sha256(data).hexdigest()


def encode(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("ascii")


# Synthetic, flat, closed subset. No real repository, signer, principal or site.
PLAN = dict(schema="fixture-v1", repository_id=101, package="org.example.fixture",
            version_code=702, version_name="fixture", base_version_code=701,
            profile="private-p9-cloud-off", cloud_mode="cloud-off",
            source_sha="a" * 40, candidate_head="b" * 40, delivery_head="c" * 40,
            candidate_run=10, candidate_attempt=2, candidate_job=11, artifact_id=12,
            delivery_run=20, delivery_attempt=1, environment_id=21,
            operation="sign-upgrade-private", site_id="fixture-site",
            origin="https://outdoor.invalid", mode="custom", audience_revision=5,
            previous_version="v8", previous_head="d" * 40, expires_at=2000)
for label in ("policy", "workflow", "actions", "zip", "cms", "apk", "payload",
              "owner_cert", "recipient", "base_apk", "base_receipt", "audience"):
    PLAN[label + "_sha256"] = digest(label.encode())


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def fingerprint(raw):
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
    return digest(b"fixture-intent-v1\0" + raw)


def check_observations(raw, observed, now):
    """Compare with independent observations. This cannot establish human intent."""
    require(fingerprint(raw) == fingerprint(encode(observed)), "drift")
    require(observed["delivery_attempt"] == 1, "rerun")
    require(now < observed["expires_at"], "expired")
    require(observed["base_version_code"] < observed["version_code"], "rollback")
    for key in ("operation", "profile", "cloud_mode", "mode", "site_id", "origin"):
        require(observed[key] == PLAN[key], "fixture policy")


def check_chain(plan, receipt, ciphertext, staged, version, deployment, audience):
    """Check joins between technical records, including independent rollback identity."""
    require(receipt["stage"] == "validated_distributable", "unvalidated")
    for flag in ("upgrade_verified", "downgrade_rejected", "upgrade_egress_denied",
                 "distributable"):
        require(receipt[flag] is True, flag)
    require(type(receipt["upgrade_api"]) is int and receipt["upgrade_api"] == 35, "wrong API")
    require(receipt["intent"] == fingerprint(encode(plan)), "different plan")
    for key in ("version_code", "source_sha", "package", "profile", "payload_sha256",
                "owner_cert_sha256", "base_version_code", "base_apk_sha256"):
        require(encode(receipt[key]) == encode(plan[key]), key)
    require(digest(ciphertext) == receipt["ciphertext_sha256"], "changed custody")
    require(staged["receipt_sha256"] == digest(encode(receipt)), "mixed receipt")
    require(staged["previous_head"] == plan["previous_head"], "concurrent promotion")
    require(staged["apk_sha256"] == receipt["apk_sha256"], "different signed APK")
    require(version["commit"] == staged["commit"], "source mismatch")
    require(version["site_id"] == deployment["site_id"] == plan["site_id"], "site mismatch")
    require(deployment["version_id"] == version["id"], "version mismatch")
    require(deployment["status"] == "succeeded", "deployment incomplete")
    for key in ("site_id", "origin", "mode", "audience_revision", "audience_sha256"):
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
                      dict(mode="owner_only"), dict(cloud_mode="p9-eu-330212"),
                      dict(origin="https://other.invalid"), dict(site_id="other")):
            plan = {**PLAN, **delta}
            with self.subTest(delta=delta), self.assertRaises(ValueError):
                check_observations(encode(plan), plan, 1000)


class Chain(unittest.TestCase):
    def setUp(self):
        self.cms = b"fixture-custody"
        self.receipt = {k: PLAN[k] for k in ("version_code", "source_sha", "package", "profile",
                        "payload_sha256", "owner_cert_sha256", "base_version_code", "base_apk_sha256")}
        self.receipt.update(stage="validated_distributable", upgrade_verified=True, upgrade_api=35,
                            downgrade_rejected=True, upgrade_egress_denied=True, distributable=True,
                            apk_sha256=digest(b"signed-fixture"), intent=fingerprint(encode(PLAN)),
                            ciphertext_sha256=digest(self.cms))
        self.staged = dict(receipt_sha256=digest(encode(self.receipt)), commit="e" * 40,
                           previous_head=PLAN["previous_head"], apk_sha256=self.receipt["apk_sha256"])
        self.version = dict(commit="e" * 40, id="v9", site_id=PLAN["site_id"])
        self.deploy = dict(version_id="v9", site_id=PLAN["site_id"], status="succeeded")
        self.audience = {k: PLAN[k] for k in ("site_id", "origin", "mode", "audience_revision",
                                              "audience_sha256")}

    def check(self):
        check_chain(PLAN, self.receipt, self.cms, self.staged, self.version, self.deploy, self.audience)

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
