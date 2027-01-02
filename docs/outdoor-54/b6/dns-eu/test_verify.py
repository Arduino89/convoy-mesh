"""Mutation tests on a fresh two-sided fake-sender JSON array, never a live export."""
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import uuid

from verify import START, SUMMARY, TURN, WINDOW, utc

sample = json.loads(Path(sys.argv[1]).read_bytes())
ids = list(dict.fromkeys(r['properties']['installation_id'] for r in sample))
a, b = ([r for r in sample if r['properties']['installation_id'] == i] for i in ids)
source = a[0]['properties']
cmd = [sys.executable, "-B", str(Path(__file__).with_name("verify.py")),
       source["build_commit"], source["app_version"]]
checks = 0


def check(rows, expected=False, trial=None):
    global checks
    if trial is None:
        trial = sample[-1]['properties']['p1_trial_id']
    result = subprocess.run(cmd + ([trial] if trial else []), input=json.dumps(rows),
                            capture_output=True, text=True, timeout=5)
    want = "EVIDENCE_COMPLETE" if expected else "INCONCLUSIVE/RETRY_DIAG"
    if result.stdout != want + "\n" or result.returncode != int(not expected) or result.stderr:
        raise AssertionError(f"Unexpected readback verdict at check {checks + 1}")
    checks += 1


def props(side, event):
    return [r['properties'] for r in side if r["event"] == event]


def change(side, event, index, **fields):
    altered = deepcopy(side)
    props(altered, event)[index].update(fields)
    return altered


trial = props(a, TURN)[0]['p1_trial_id']
check(sample, True, trial)
check(list(reversed(sample)) + sample, True)
check([{**r, "timestamp": r["timestamp"].replace("Z", "+00:00")} for r in sample], True)
check(sample, trial='')
flags = deepcopy(sample)
for item in flags:
    del item["properties"]["$process_person_profile"], item["properties"]["$geoip_disable"]
    assert len(item["timestamp"].split(".")[1]) == 4  # msec + Z
check(flags, True)
check(a + change(b, START, 0, **{"$geoip_disable": False}))
check(a + change(b, TURN, -1, p1_late=1))
check(a)
check(a + a)
check(sample[:-1])
check(sample + change(a, TURN, 0, p1_query=9999))  # conflicting UUID
check(a + change(b, START, 0, build_commit='f' * 40))
check(a + change(b, WINDOW, 0, trace_omitted=1))
check(a + change(b, WINDOW, 0, startError=1))
check(a + change(b, WINDOW, 0, tester_alias="forbidden"))
check(a + change(b, WINDOW, 0, seq_no=0))
check(a + change(b, WINDOW, 0, seq_no=1.5))
check(a + change(b, SUMMARY, -1, prior_identity_sha256="f" * 64))
check(a + change(b, SUMMARY, -1, dropped_unsent=1))
check(a + change(b, SUMMARY, -1, final=False))
check(a + change(b, SUMMARY, -1, p1_partial=True))
check(a + change(b, SUMMARY, -1, p1_turns=13))
check(a + change(b, TURN, -1, p1_turn=1))
check(a + change(b, TURN, 0, p1_up=0))
check(a + change(b, TURN, 0, p1_down=0))
check(a + change(b, TURN, -1, p1_gap=1))
check(a + change(b, TURN, -1, p1_partial=True))
check(a + change(b, TURN, -1, p1_kept=9999))
check(a + change(b, TURN, -1, p1_channel_lost=1))
check(a + change(b, TURN, -1, p1_txt_budget=1))
check(a + change(b, TURN, -1, p1_final_state=0))
check(a + change(b, TURN, -1, p1_query=65536))
check(a + change(b, TURN, -1, p1_owner=props(a, TURN)[-1]['p1_owner']))
check(a + change(b, TURN, -1, p1_injected=1))
check(a + change(b, TURN, -1, p1_local=16))
check(a + change(b, TURN, -1, p1_trial_id=""))
check(a + change(b, TURN, -1, p1_schema=True))

# Same two installations, same source, same times, new sessions and trigger.
# Both trials separately complete. Mixing just one side must always fail.
second = hashlib.sha256(("second:" + trial).encode()).hexdigest()


def new_trial(side):
    rows = sorted(deepcopy(side), key=lambda r: r["properties"]["seq_no"])
    sid, chain = str(uuid.uuid4()), ""
    for row in rows:
        row["uuid"] = str(uuid.uuid4())
        p = row["properties"]
        p["session_id"] = sid
        if "p1_trial_id" in p:
            p["p1_trial_id"] = second
        if row["event"] == SUMMARY:
            p["prior_identity_sha256"] = chain
        chain = hashlib.sha256(f"{chain}|{row['uuid']}|{utc(row['timestamp'])}".encode()).hexdigest()
    return rows


c, d = new_trial(a), new_trial(b)
check(c + d, True, second)
check(c + d, trial=trial)
check(a + d)
check(b + c)
check(a + change(b, SUMMARY, -1, p1_trial_id=second))
check(a + change(b, TURN, 0, p1_trial_id=second))
check(a + d + a)
check(sample + c)
check(sample + c + d)
print(f"PASS {checks} offline checks including two individually complete trials, mixed retries rejected")
