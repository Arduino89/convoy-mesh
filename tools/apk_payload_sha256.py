"""Fingerprint and verify installed APK payload entries across CI build and re-signing.

Limits of payload_sha256 alone:
- Hashes sorted (entry_name, uncompressed_entry_sha256) excluding directory entries
  and JAR v1 signature files META-INF/(MANIFEST.MF|*.(SF|RSA|DSA|EC)).
- Does NOT by itself authenticate the APK v2/v3 Signing Block, ZIP compression
  modes (STORED vs DEFLATED), or 16 KiB ELF page alignment.
Therefore, protected signing pairs payload_sha256 with --verify-signed (which
enforces exact entry-manifest, compression-mode, size and CRC invariance on all
non-signature entries plus raw container change), zipalign -c -P 16 4, aapt
badging checks, and ConvoyApkCertificate whole-APK v2+ signature verification.
"""
from collections import Counter
import hashlib
from pathlib import Path
import re
import sys
import zipfile

SIGNATURE_RE = re.compile(r"META-INF/(?:MANIFEST\.MF|[^/]+\.(?:SF|RSA|DSA|EC))", re.I)


def _validate_names(names):
    if len(set(names)) != len(names):
        raise ValueError("Duplicate ZIP entry names in APK")
    if "AndroidManifest.xml" not in names or "classes.dex" not in names:
        raise ValueError("Missing required AndroidManifest.xml or classes.dex entry")
    for name in names:
        if name.startswith("/") or "\\" in name or ".." in name.split("/"):
            raise ValueError(f"Unsafe ZIP entry path: {name!r}")


def payload_sha256(path):
    digest = hashlib.sha256()
    with zipfile.ZipFile(path) as apk:
        names = apk.namelist()
        _validate_names(names)
        for name in sorted(names):
            if name.endswith("/") or SIGNATURE_RE.fullmatch(name):
                continue
            encoded = name.encode("utf-8")
            digest.update(len(encoded).to_bytes(4, "big"))
            digest.update(encoded)
            with apk.open(name) as entry:
                digest.update(hashlib.file_digest(entry, "sha256").digest())
    return digest.hexdigest()


def _non_signature_manifest(path):
    manifest = {}
    with zipfile.ZipFile(path) as apk:
        infos = apk.infolist()
        _validate_names([info.filename for info in infos])
        for info in infos:
            name = info.filename
            if name.endswith("/") or SIGNATURE_RE.fullmatch(name):
                continue
            with apk.open(name) as entry:
                entry_sha = hashlib.file_digest(entry, "sha256").hexdigest()
            manifest[name] = (
                info.compress_type,
                info.file_size,
                info.compress_size,
                info.CRC,
                entry_sha,
            )
    return manifest


def _diagnostic_prefix_summary(path):
    manifest = _non_signature_manifest(path)
    grouped = {}
    counts = Counter()
    for name in sorted(manifest):
        prefix = "/".join(name.split("/")[:2]) if name.startswith("lib/") else name.split("/")[0]
        grouped.setdefault(prefix, hashlib.sha256())
        counts[prefix] += 1
        grouped[prefix].update(f"{name}:{manifest[name][1]}:{manifest[name][4]}\n".encode("utf-8"))
    lines = [f"non_signature_entries={len(manifest)}"]
    for prefix in sorted(grouped):
        lines.append(f"prefix={prefix} count={counts[prefix]} sha256={grouped[prefix].hexdigest()}")
    return "\n".join(lines)


def _file_sha256(path):
    with Path(path).open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def verify_input(apk_path, expected_payload):
    if not re.fullmatch(r"[0-9a-f]{64}", expected_payload):
        raise ValueError("Expected 64-hex SHA-256 payload digest")
    actual = payload_sha256(apk_path)
    if actual != expected_payload:
        sys.stderr.write(
            f"APK payload mismatch before signing: expected {expected_payload}, got {actual}\n"
            f"{_diagnostic_prefix_summary(apk_path)}\n"
        )
        return 1
    return 0


def verify_signed(input_apk, signed_apk, expected_payload):
    if verify_input(input_apk, expected_payload) != 0:
        return 1
    signed_payload = payload_sha256(signed_apk)
    if signed_payload != expected_payload:
        sys.stderr.write(
            f"Signed APK payload diverged: expected {expected_payload}, got {signed_payload}\n"
            f"{_diagnostic_prefix_summary(signed_apk)}\n"
        )
        return 1
    before = _non_signature_manifest(input_apk)
    after = _non_signature_manifest(signed_apk)
    if before != after:
        changed = sorted(set(before) ^ set(after)) or sorted(
            key for key in before if before[key] != after[key]
        )
        sys.stderr.write(
            f"Non-signature ZIP entry metadata or compression changed during signing: {changed[:10]}\n"
        )
        return 1
    if _file_sha256(input_apk) == _file_sha256(signed_apk):
        sys.stderr.write("Signed APK container bytes are unchanged from signing input\n")
        return 1
    return 0


def main(argv):
    if len(argv) == 2 and not argv[1].startswith("-"):
        print(payload_sha256(argv[1]))
        return 0
    if len(argv) == 4 and argv[1] == "--verify-input":
        return verify_input(argv[2], argv[3])
    if len(argv) == 5 and argv[1] == "--verify-signed":
        return verify_signed(argv[2], argv[3], argv[4])
    sys.stderr.write(
        "Usage:\n"
        "  apk_payload_sha256.py <apk>\n"
        "  apk_payload_sha256.py --verify-input <apk> <expected_payload_sha256>\n"
        "  apk_payload_sha256.py --verify-signed <input_apk> <signed_apk> <expected_payload_sha256>\n"
    )
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
