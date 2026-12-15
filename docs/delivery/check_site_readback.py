"""Offline regression for the independent HTTP delivery receipt."""
import hashlib
import io
import json
from pathlib import Path
import sys
import unittest
from urllib.error import HTTPError

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from convoy_site_readback import ORIGIN, live_reader, verify


class Readback(unittest.TestCase):
    def setUp(self):
        self.files = {}
        self.public = set()
        for v, prefix in [(42, "beta42/"), (43, "")]:
            data = bytes([v]) * 8388609
            receipt = dict(apk_sha256=hashlib.sha256(data).hexdigest(),
                           apk_bytes=len(data), version_code=v,
                           package="fixture", certificate_sha256="fixture")
            if v == 42:
                base = receipt["apk_sha256"]
            else:
                receipt.update(base_version_code=42, base_apk_sha256=base,
                               stage="validated_distributable",
                               upgrade_verified=True, distributable=True)
                self.expected = receipt
            self.files[prefix+"receipt.json"] = json.dumps(receipt).encode()
            self.files[prefix+"index.html"] = (
                f"{receipt['apk_sha256']} Convoy-Outdoor-Beta-{v}.apk /beta42/index.html").encode()
            self.files[prefix+"download.js"] = (
                f"{receipt['apk_sha256']} {len(data)} fetch('beta{v}-1-1/part-' + i)").encode()
            self.files[f"beta{v}-1-1/part-00"] = data[:-1]
            self.files[f"beta{v}-1-1/part-01"] = data[-1:]

    def open(self, request, timeout):
        if isinstance(request, str):
            if request not in self.public:
                raise HTTPError(request, 401, "", {}, None)
            return io.BytesIO()
        self.assertEqual(request.get_header("Oai-sites-authorization"), "Bearer fixture")
        response = io.BytesIO(self.files[request.full_url.removeprefix(ORIGIN+"/")])
        response.status = 200
        return response

    def test_both_versions(self):
        self.assertEqual(verify(self.expected, live_reader("fixture", self)), {42: 2, 43: 2})

    def test_wrong_digest(self):
        self.files["beta43-1-1/part-01"] = b"x"
        with self.assertRaisesRegex(ValueError, "digest"):
            verify(self.expected, live_reader("fixture", self))

    def test_exposed_last_rollback_part(self):
        self.public.add(ORIGIN + "/beta42-1-1/part-01")
        with self.assertRaisesRegex(ValueError, "Anonymous"):
            verify(self.expected, live_reader("fixture", self))


if __name__ == "__main__":
    unittest.main()
