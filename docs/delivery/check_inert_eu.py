"""Block 2. Synthetic fixture only, no APK, service, owner input or beta credential."""
import ctypes as c
import errno
from hashlib import sha256
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import unittest


# Reviewed controller constants. No candidate-supplied digest or executable input.
PROFILE = "private-p9-eu-330212"
MODE = "p9-eu-330212"
PIN = "298585f41ccc47b75e40d750e9508cce34c2adf3a1ffd61ff46c85a5b2ce7d4e"
SOURCE = "33b26ecae6607d88ced88626f89bc7084b79974fc5c4dfb70327d1403eb029eb"
RESULT = "fd7b6c064d013f9656458daef7712d7bcf01183d270ce1fa928706d7b811a090"


def restrict():
    """Linux libseccomp default deny. Apply before reading the bounded fixture pipe."""
    lib = c.CDLL("libseccomp.so.2")
    lib.seccomp_init.argtypes = [c.c_uint32]
    lib.seccomp_init.restype = c.c_void_p
    lib.seccomp_rule_add.argtypes = [c.c_void_p, c.c_uint32, c.c_int, c.c_uint]
    lib.seccomp_load.argtypes = [c.c_void_p]
    lib.seccomp_syscall_resolve_name.argtypes = [c.c_char_p]
    ctx = lib.seccomp_init(0x00050000 | errno.EPERM)  # SCMP_ACT_ERRNO
    if not ctx:
        raise RuntimeError("no filter")
    for name in b"read write exit exit_group close brk mmap munmap mremap futex rt_sigreturn".split():
        nr = lib.seccomp_syscall_resolve_name(name)
        if nr < 0 or lib.seccomp_rule_add(ctx, 0x7fff0000, nr, 0):  # SCMP_ACT_ALLOW
            raise RuntimeError("filter setup")
    if lib.seccomp_load(ctx):
        raise RuntimeError("filter unavailable")


def worker():
    restrict()
    # Do not attempt to contact any host, even if the filter is ineffective.
    for probe in (lambda: socket.socket(socket.AF_INET, socket.SOCK_STREAM),
                  lambda: socket.socket(socket.AF_UNIX), lambda: os.open("/dev/null", os.O_RDONLY)):
        try:
            probe()
        except PermissionError as error:
            if error.errno != errno.EPERM:
                return 3
        else:
            return 3
    data = json.loads(sys.stdin.buffer.read(1025))
    if (set(data) != {"profile", "cloud_mode", "version", "input", "source"} or
            not all(type(data[k]) is str for k in ("profile", "cloud_mode", "input", "source")) or
            data["profile"] != PROFILE or data["cloud_mode"] != MODE or
            type(data["version"]) is not int or data["version"] != 702):
        return 4
    value = data["input"].encode()
    source = data["source"].encode()
    if not value.startswith(b"phc_synthetic_") or sha256(value).hexdigest() != PIN:
        return 5
    if sha256(source).hexdigest() != SOURCE:
        return 6
    artifact = b"\n".join((source, PROFILE.encode(), value))
    if sha256(artifact).hexdigest() != RESULT:
        return 7
    os.write(1, artifact)
    return 0


def prepare(request, pin):
    # The independent reference must be present *before* admitting data to the worker.
    if type(pin) is not str or pin != PIN:
        raise ValueError("unapproved EU reference")
    payload = json.dumps(request).encode()
    if len(payload) > 1024:
        raise ValueError("size")
    proc = subprocess.run([sys.executable, "-I", "-S", str(Path(__file__).resolve()), "--fixture"],
                          env={}, input=payload, capture_output=True, close_fds=True, timeout=5)
    if proc.returncode or proc.stderr:
        raise ValueError(f"fixture rejected ({proc.returncode})")
    readback(proc.stdout)
    return proc.stdout


def readback(artifact):
    if sha256(artifact).hexdigest() != RESULT:
        raise ValueError("artifact")


FIXTURE = dict(profile=PROFILE, cloud_mode=MODE, version=702, input="phc_synthetic_fixture_only_330212",
               source="INERT-CANDIDATE-NO-APK")


class CandidateTest(unittest.TestCase):
    def test_isolated_eu(self):
        artifact = prepare(FIXTURE, PIN)
        self.assertEqual(sha256(artifact).hexdigest(), RESULT)

    def test_pin(self):
        for bad in (None, "", "0" * 64, 42):
            with self.subTest(pin=bad), self.assertRaisesRegex(ValueError, "reference"):
                prepare(FIXTURE, bad)

    def test_policy_and_bytes(self):
        for delta, code in [
            (dict(profile="private-p9-cloud-off", cloud_mode="cloud-off"), 4),
            (dict(profile="private-ble-cloud-off"), 4), (dict(version=True), 4),
            (dict(cloud_mode="cloud-off"), 4), (dict(pin=PIN), 4), (dict(keystore="dummy"), 4),
            (dict(transport="dummy"), 4), (dict(input="phc_synthetic_changed"), 5),
            (dict(source="untrusted content"), 6),
        ]:
            with self.subTest(delta=delta), self.assertRaisesRegex(ValueError, rf"rejected \({code}\)"):
                prepare(dict(FIXTURE, **delta), PIN)

    def test_artifact(self):
        data = prepare(FIXTURE, PIN)
        with self.assertRaisesRegex(ValueError, "artifact"):
            readback(data[:-1] + b"X")


if __name__ == "__main__":
    if sys.argv[1:] == ["--fixture"]:
        sys.exit(worker())
    unittest.main()
