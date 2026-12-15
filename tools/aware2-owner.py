"""Owner workstation only: provision once, keep the encrypted PKCS12 offline."""
import base64
import getpass
import os
import hashlib
import json
from pathlib import Path
import subprocess as sp
import sys

repo = "Arduino89/convoy-mesh"
env = "convoy-beta-signing"
store = Path.home() / "Convoy-Aware-LAB.p12"
keys = ["CONVOY_AWARE_KEYSTORE_BASE64", "CONVOY_AWARE_KEYSTORE_PASSWORD"]

def run(*cmd, data=None):
    return sp.run(cmd, input=data, stdout=sp.PIPE, check=True).stdout

os.umask(0o077)
if not sys.stdin.isatty():
    sys.exit("Use an interactive private terminal")
if run("gh","api","user","--jq",".login").strip() != b"Arduino89":
    sys.exit("Owner login required")
names = {s["name"] for s in json.loads(run("gh","secret","list","-R",repo,"--env",env,"--json","name"))}
if names.intersection(keys) and not store.exists():
    sys.exit("Existing LAB binding: recover the original keystore before proceeding")
if not store.exists():
    print("New LAB identity. Save a unique password in your password manager.",flush=True)
    sp.run(["keytool","-genkeypair","-alias","aware-lab","-keyalg","RSA","-keysize","3072",
            "-storetype","PKCS12","-keystore",str(store),"-validity","10000",
            "-dname","CN=Convoy Aware LAB"],check=True)
    store.chmod(0o600)
password = getpass.getpass("LAB keystore password: ").encode()
cert = run("keytool","-exportcert","-keystore",str(store),"-alias","aware-lab",data=password+b"\n")
if not cert:
    sys.exit("No certificate")
pin = hashlib.sha256(cert).hexdigest()
print("Keep private backup of",store,"and password separately.")
for name, data in zip(keys,[base64.b64encode(store.read_bytes()),password]):
    if name not in names:
        sp.run(["gh","secret","set",name,"-R",repo,"--env",env],input=data,check=True)
print("AWARE LAB2 APPROVO FIRMA EU 330212 a400df001cfae2a4a1bc2269d92dc7b9bbfcd645 ec60375f5b014b895bc8ec44669bece87ca22216b7cedc5f8bc00d32d27680c5",pin)
