"""Separate private Git and post-deployment HTTP checks. Token only on stdin."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

ORIGIN = "https://convoy-outdoor-beta-23.arduino89.chatgpt.site"


class SameOrigin(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if urllib.parse.urlsplit(newurl)[:2] != urllib.parse.urlsplit(ORIGIN)[:2]:
            return None
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def require(ok, message):
    if not ok:
        raise ValueError(message)


def verify(expected, read):
    version, base = expected["version_code"], expected["base_version_code"]
    require(expected["stage"] == "validated_distributable" and
            expected["upgrade_verified"] is True and expected["distributable"] is True,
            "Expected validated checkpoint")
    counts = {}
    for number, prefix in [(version, ""), (base, f"beta{base}/")]:
        receipt = json.loads(read(prefix + "receipt.json"))
        sha = expected["base_apk_sha256"] if prefix else expected["apk_sha256"]
        require((prefix or receipt == expected) and receipt["version_code"] == number
                and receipt["package"] == expected["package"]
                and receipt["certificate_sha256"] == expected["certificate_sha256"]
                and receipt["apk_sha256"] == sha, "Receipt mismatch")
        html = read(prefix + "index.html").decode()
        require(sha in html and f"Convoy-Outdoor-Beta-{number}.apk" in html
                and (prefix or f"/beta{base}/index.html" in html), "Wrong page")
        js = read(prefix + "download.js").decode()
        paths = re.findall(r"fetch\('/?(beta\d+-\d+-\d+)/part-'", js)
        require(len(paths) == 1 and paths[0].startswith(f"beta{number}-")
                and sha in js and str(receipt["apk_bytes"]) in js, "Wrong download script")
        remaining = receipt["apk_bytes"]
        digest = hashlib.sha256()
        index = 0
        while remaining > 0:
            size = min(8388608, remaining)
            data = read(f"{paths[0]}/part-{index:02}")
            require(len(data) == size, "Fragment size mismatch")
            digest.update(data)
            remaining -= size
            index += 1
        require(index and digest.hexdigest() == sha, "APK digest mismatch")
        counts[number] = index
    return counts


def live_reader(token, opener):
    require(re.fullmatch(r"[a-zA-Z0-9_-]+", token), "Invalid credential")

    def read(path):
        url = ORIGIN + "/" + path
        try:
            with opener.open(url, timeout=30):
                raise ValueError("Anonymous read succeeded")
        except urllib.error.HTTPError as error:
            require(error.code in (401, 403), "Unexpected anonymous status")
        req = urllib.request.Request(url, headers={"OAI-Sites-Authorization": "Bearer " + token})
        with opener.open(req, timeout=30) as response:
            require(response.status == 200, "Incomplete response")
            return response.read(8388609)
    return read


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("receipt", type=Path)
    parser.add_argument("--source", type=Path)
    args = parser.parse_args()
    expected = json.loads(args.receipt.read_text())
    if args.source:
        verify(expected, lambda path: (args.source / path).read_bytes())
    else:
        require(not sys.stdin.isatty(), "Use a secure input pipe")
        read = live_reader(sys.stdin.readline().strip(), urllib.request.build_opener(SameOrigin()))
        require(expected["apk_sha256"].encode() in read(""), "Wrong live root")
        counts = verify(expected, read)
        print(json.dumps({"state": "HTTP_VERIFIED", "anonymous_denied": True,
                          "origin": ORIGIN, "parts": counts, "receipt": expected}))
