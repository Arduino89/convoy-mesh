"""Reproduce the Work gaps and test field checks on synthetic P9 sender output only."""
import contextlib
from copy import deepcopy
from datetime import datetime, timedelta, timezone
import hashlib
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
from readback import (COLUMNS, ERRORS, LIMIT, START, SUMMARY, TURN, WINDOW, check,
                      query, require, utc, verify)

sample = json.loads(Path(sys.argv[1]).read_bytes())
ids = list(dict.fromkeys(r['properties']['installation_id'] for r in sample))
a, b = ([r for r in sample if r['properties']['installation_id'] == i] for i in ids)
pairs = [a, b]
start = datetime(2026, 12, 30, 8, 0, tzinfo=timezone.utc)
source = a[0]['properties']


def turns(side):
    return [r['properties'] for r in side if r['event'] == TURN]


def stamp(base, ms):
    return utc((base + timedelta(milliseconds=ms)).isoformat())


# Replace the instantaneous mock's two clocks with explicit readings.
# B's wall clock runs 43 s ahead. Monotonic offsets are separately bracketed.
for i, side in enumerate(pairs):
    require([r['event'] for r in side] == [START, WINDOW, TURN, TURN, SUMMARY])
    turns(side)[0].update(p1_up_ms=3000, p1_down_ms=9000)
    chain = ''
    for r, ms in zip(side, [0, 24000, 25700, 25700, 25700]):
        r['timestamp'] = stamp(start, ms + i * 43000)
        p = r['properties']
        p['elapsed_ms'] = min(24000, ms)
        if r['event'] == SUMMARY:
            p['prior_identity_sha256'] = chain
        chain = hashlib.sha256(f"{chain}|{r['uuid']}|{r['timestamp']}".encode()).hexdigest()


plan = dict(
    project_id=330212, build_commit=source['build_commit'], app_version=source['app_version'],
    trial=turns(a)[0]['p1_trial_id'], return_ms=[10000, 10100],
    sides=[
        dict(installation_id=ids[i], session_id=side[0]['properties']['session_id'],
             from_utc=stamp(start, i*43000-1000), to_utc=stamp(start, i*43000+60000),
             arm_ms=[i*15, i*15+50], stop_ms=[24000, 24100])
        for i, side in enumerate(pairs)
    ],
)


def alter(index, **fields):
    other = deepcopy(b)
    turns(other)[index].update(fields)
    return a + other


def substitute():
    other = deepcopy(b)
    for row in other:
        row['properties']['installation_id'] = 'e'*64
    return a + other


mixed = substitute()
reversed_link = alter(0, p1_up_ms=9000, p1_down_ms=3000)
disjoint = alter(1, p1_begin=40000, p1_end=52000, p1_adv_ms=40020)
if sys.argv[2:] == ['--baseline']:
    # Failure criteria against the original executable structural checker.
    for rows in (a+b, mixed, reversed_link, disjoint):
        verify(rows, plan['build_commit'], plan['app_version'], plan['trial'])
    print('RED original EVIDENCE_COMPLETE for substituted installation, inverted link and disjoint recovery')
    sys.exit(0)


def pages(rows):
    results = []
    for rn, row in enumerate(rows, 1):
        p = row['properties']
        require(set(p) <= set(COLUMNS) | {'distinct_id'})
        results.append([rn, len(rows), row['uuid'], row['timestamp'][:-1], row['event'], p['distinct_id'],
                        0, [json.dumps(p[k]) if k in p else '' for k in COLUMNS]])
    return [results[i:i+LIMIT] for i in range(0, len(results), LIMIT)]


checks = 0


def test(rows=sample, ok=False, evidence=plan, projection=None, contains=None):
    global checks
    results = pages(rows) if projection is None else projection
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        try:
            check(evidence, results)
        except ERRORS:
            passed = False
        else:
            passed = True
    if ok != passed or (contains and contains not in out.getvalue()):
        raise AssertionError(f'Unexpected readback verdict at check {checks + 1}')
    require(all(i not in out.getvalue() for i in ids))
    checks += 1


test(ok=True, contains='OVERLAP_CONDITIONAL turns=2,2 minimum_ms=11900')
# The detached receipt and final all use exactly the same elapsed_ms.
tail_mismatch = deepcopy(sample)
tail_mismatch[-1]['properties']['elapsed_ms'] += 1
impossible_span = deepcopy(sample)
for r in impossible_span:
    r['properties']['elapsed_ms'] = 0
test(tail_mismatch)
test(impossible_span)
test(mixed)
test(reversed_link)
test(disjoint, contains='STRUCTURE_MATCHED')
test(alter(1, p1_query_ms=1))
test(alter(1, p1_adv_ms=11200))
test(alter(0, p1_up_ms=12000, p1_down_ms=13000))
test(alter(1, p1_down_ms=3))
test(alter(0, p1_up_ms=0, p1_down_ms=0))
test(alter(0, p1_query_ms=5000, p1_up_ms=3000, p1_down_ms=9000))
test(alter(0, p1_up_ms=3020, p1_down_ms=12015), True, dict(plan,return_ms=[13000,13100]))
test(alter(0, p1_up_ms=3020, p1_down_ms=12100), evidence=dict(plan,return_ms=[13000,13100]))
test(evidence=dict(plan, project_id=330211))
test(evidence=dict(plan, trial='0'*64))
test(evidence=dict(plan, trial=None))
test(evidence=dict(plan, return_ms=None), contains='STRUCTURE_MATCHED')
test(evidence=dict(plan, return_ms=[8500, 9200]))
test(evidence=dict(plan, return_ms=[23990, 24050]))
test(evidence=dict(plan, build_commit='f'*40))
test(evidence=dict(plan, app_version='0.7.7-outdoor+55'))
for wrong in (dict(session_id=plan['sides'][1]['session_id']),
              dict(installation_id='d'*64),
              dict(from_utc=stamp(start, 1000)), dict(to_utc=stamp(start, 24050)),
              dict(arm_ms=None), dict(arm_ms=[9000, 9500]), dict(stop_ms=[2000,3000])):
    amended = deepcopy(plan)
    amended['sides'][0].update(wrong)
    test(evidence=amended)
test(a, contains='B unique_rows=0 turn_rows=0')
test([r for r in sample if 'p1_trial_id' in r['properties']])
test(sample[:-1])
test(sample + alter(0, p1_up_ms=3333))
test(list(reversed(sample)) * 4, True)
no_handshake = deepcopy(sample)
for r in no_handshake:
    p = r['properties']
    if r['event'] in (TURN, SUMMARY):
        p.pop('p1_trial_id', None)
        p.update(p1_partial=True)
    if r['event'] == TURN:
        p.update(p1_up=0, p1_down=0, p1_up_ms=0, p1_down_ms=0)
    if r['event'] == WINDOW:
        p.pop('linkUp', None)
        p.pop('linkDown', None)
test(no_handshake, evidence=dict(plan,trial=None,return_ms=None), contains='B unique_rows=5 turn_rows=2')
test(no_handshake)
many = pages(sample*7)
for broken in (many[1:], many[:-1], many[:1]+many[2:], many[:1]+many, many[::-1], []):
    test(projection=broken)
test(projection=many, ok=True)
# Shape observed in the connector with synthetic scalar probes.
header = "rn|n|toString(uuid)|toString(timestamp, 'UTC')|event|distinct_id|forbidden|cells"
tables = [header + '\n' + '\n'.join('|'.join(map(str, row)) for row in page) for page in many]
test(projection=tables, ok=True)
test(projection=[tables[0].replace('forbidden', 'unknown'), *tables[1:]])
test(projection=[tables[0][:-4], *tables[1:]])
test(projection=tables[:-1])
test(projection=[sum(many, [])])
for idx,value in ((0,3), (1,9), (6,1), (7,[])):
    altered = pages(sample)
    altered[0][0][idx] = value
    test(projection=altered)
# Verify a constant +28 s shift between the two native clocks can align
# otherwise disjoint recoveries without assuming either wall clock was right.
shift = deepcopy(b)
for p in turns(shift):
    for k in ('begin','end','adv_ms','query_ms','up_ms','down_ms'):
        key = 'p1_'+k
        if k in ('begin','end') or p[key]:
            p[key] += 28000
aligned = deepcopy(plan)
aligned['sides'][0].update(arm_ms=[28000,28050])
for side in aligned['sides']:
    side.update(stop_ms=[52000,52100])
aligned.update(return_ms=[38000,38100])
test(a+shift,True,aligned)
restored = deepcopy(sample)
for side in (restored[:5],restored[5:]):
    for r in side:
        if r['event'] == WINDOW:
            r['properties'].update(linkUp=2,linkDown=2)
    turns(side)[1].update(p1_up=1,p1_down=1,p1_up_ms=18000,p1_down_ms=23500)
test(restored,True)
test(restored,evidence=dict(plan,return_ms=[19000,19020]))
reversed_second = deepcopy(restored)
turns(reversed_second)[1].update(p1_up_ms=23000,p1_down_ms=15000)
test(reversed_second)
bad_window = deepcopy(sample)
for r in bad_window:
    if r['event']==WINDOW:
        r['properties']['finishError']=1
test(bad_window)
test(evidence=dict(plan,return_ms=[24000,23000]))
test(evidence=dict(plan,trial=''))
test(a+shift)
with tempfile.TemporaryDirectory() as directory:
    conf = Path(directory,'synthetic.json')
    conf.write_text(json.dumps(plan))
    cmd = [sys.executable,'-IB',str(here / 'readback.py'),str(conf)]
    for data, rc in ((json.dumps(pages(sample)),0), (json.dumps(pages(disjoint)),1), ('{}',1)):
        proc = subprocess.run(cmd, text=True, input=data, capture_output=True, timeout=5)
        require(proc.returncode == rc and not proc.stderr)
        require(proc.stdout.endswith(('EVIDENCE_COMPLETE\n','INCONCLUSIVE/RETRY_DIAG\n')[rc]))
        checks += 1
    sql = query(plan, LIMIT)
    require('LIMIT 32 OFFSET 32' in sql and 'p1_trial_id' not in sql.split('WHERE')[-1])
    require(all(s['session_id'] in sql for s in plan['sides']))
    checks += 1
print(f'GREEN {checks} offline field checks including pins, pages, local chronology and separate alignment')
