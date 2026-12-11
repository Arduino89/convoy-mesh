"""Fingerprint all installed APK entries, independent of ZIP order and signatures."""
import hashlib
import re
import sys
import zipfile


def payload_sha256(path):
    digest = hashlib.sha256()
    signature = re.compile(r"META-INF/(?:MANIFEST\.MF|[^/]+\.(?:SF|RSA|DSA|EC))", re.I)
    with zipfile.ZipFile(path) as apk:
        names = apk.namelist()
        if len(set(names)) != len(names) or "AndroidManifest.xml" not in names:
            raise ValueError("Invalid APK entry list")
        for name in sorted(names):
            if name.endswith("/") or signature.fullmatch(name):
                continue
            encoded = name.encode("utf-8")
            digest.update(len(encoded).to_bytes(4, "big"))
            digest.update(encoded)
            with apk.open(name) as entry:
                digest.update(hashlib.file_digest(entry, "sha256").digest())
    return digest.hexdigest()


if __name__ == "__main__":
    print(payload_sha256(sys.argv[1]))
