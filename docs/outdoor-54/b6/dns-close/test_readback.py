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
                      query, require, utc, verify, TURN_KEYS)


def synthetic():
    """Same two roles as eu_test.dart, for a Python-only replay without a sender dump."""
    for i in range(2):
        uid = f'0000000{i}-0000-4000-8000-00000000000'
        for n, event in enumerate((START, WINDOW, TURN, TURN, SUMMARY)):
            p = dict(installation_id=str(i+1)*64, distinct_id=str(i+3)*64,
                     session_id=uid+'8', consent_gen=uid+'9', seq_no=n,
                     app_version='0.7.7-outdoor+54', version_code=54, build_commit='b'*40,
                     schema_version=2, transport='wifi_direct_p9', protocol_version=9,
                     diag_channel='private_beta_auto', p1_schema=1)
            if event == WINDOW:
                p.update(start=1, stop=1, trace_omitted=0, windowMs=24000, linkUp=1, linkDown=1)
            if event in (TURN, SUMMARY):
                p.update(p1_trial_id='a'*64, p1_turns=2, p1_partial=False)
            if event == SUMMARY:
                p.update(final=True, total_seq_events=5, dropped_unsent=0)
            if event == TURN:
                owner = int(n == 2+i)
                hit = (1-owner)*int(n == 2)
                begin = (n-2)*12000
                p.update(dict.fromkeys(TURN_KEYS, 0))
                p.update(p1_turn=n-1, p1_begin=begin, p1_end=begin+12000, p1_owner=owner,
                         p1_up=int(n == 2), p1_down=int(n == 2), p1_adv=owner,
                         p1_adv_ms=owner*(begin+20), p1_query_ms=(1-owner)*(begin+50),
                         p1_listeners=1-owner, p1_query=1-owner, p1_query_calls=1-owner,
                         p1_txt_in=hit-owner, p1_txt_sent=hit, p1_txt_ok=hit, p1_kept=hit,
                         p1_svc_in=-owner, p1_state=1-owner, p1_final_state=2, p1_closed=1,
                         p1_local=1, p1_requests=1, p1_stop_scan=1, p1_cancel=1,
                         p1_remove=1, p1_remove_ack=1, p1_checks=1, p1_absent=1)
            yield dict(event=event, uuid=uid+str(n), properties=p)


sample = list(synthetic()) if sys.argv[1] == '--synthetic' else json.loads(Path(sys.argv[1]).read_bytes())
ids = list(dict.fromkeys(r['properties']['installation_id'] for r in sample))
a, b = ([r for r in sample if r['properties']['installation_id'] == i] for i in ids)
pairs = [a, b]
start = datetime(2026, 12, 30, 8, 0, tzinfo=timezone.utc)
source = a[0]['properties']


def turns(side):
    return [r['properties'] for r in side if r['event'] == TURN]


def stamp(base, ms):
    return utc((base + timedelta(milliseconds=ms)).isoformat())


def schedule(side, i, edges):
    duration = 24000
    chain = ''
    for seq, (r, ms) in enumerate(zip(side, [0, *edges, *[duration+1700]*3], strict=True)):
        r['timestamp'] = stamp(start, ms + i * 43000)
        p = r['properties']
        p.update(seq_no=seq, elapsed_ms=min(duration, ms))
        if r['event'] == SUMMARY:
            p.update(prior_identity_sha256=chain, total_seq_events=len(side))
        chain = hashlib.sha256(f"{chain}|{r['uuid']}|{r['timestamp']}".encode()).hexdigest()


# Replace the instantaneous mock's two clocks with explicit readings.
# B's wall clock runs 43 s ahead. Monotonic offsets are separately bracketed.
for i, side in enumerate(pairs):
    require([r['event'] for r in side] == [START, WINDOW, TURN, TURN, SUMMARY])
    turns(side)[0].update(p1_up_ms=3000, p1_down_ms=9000)
    schedule(side, i, [24000])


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
outside = alter(1, p1_begin=40000, p1_end=52000, p1_adv_ms=40020)
# Both sides must pass local chronology. Only the bilateral check can reject.
disjoint = deepcopy(alter(1, p1_begin=17000, p1_adv_ms=17020))
turns(disjoint)[1]['p1_end'] = 16000
if sys.argv[2:] == ['--baseline']:
    # Failure criteria against the original executable structural checker.
    for rows in (a+b, mixed, reversed_link, outside, disjoint):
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


def split(side, i, edge=15000):
    rows = deepcopy(side)
    rows.insert(1, deepcopy(rows[1]))
    rows[1]['uuid'] = f'0000000{i}-0000-4000-8000-000000000006'
    first, last = (r['properties'] for r in rows[1:3])
    first.pop('stop')
    last.pop('start')
    first.update(windowMs=edge, linkUp=1, linkDown=1)
    last.update(windowMs=24000-edge, linkUp=1, linkDown=1)
    schedule(rows, i, [edge, 24000])
    return rows


def buckets(rows, up, down):
    other = deepcopy(rows)
    for r, u, d in zip(other[1:3], up, down):
        r['properties'].update(linkUp=u, linkDown=d)
    return other


restored = deepcopy(sample)
for side in (restored[:5],restored[5:]):
    side[1]['properties'].update(linkUp=2,linkDown=2)
    turns(side)[1].update(p1_up=1,p1_down=1,p1_up_ms=18000,p1_down_ms=23500)
two = split(restored[:5], 0) + split(restored[5:], 1)
packed = buckets(two, (2,0), (2,0))
for key in ('linkUp', 'linkDown'):
    del packed[2]['properties'][key]
short = deepcopy(sample)
schedule(short[:5], 0, [250])
late = alter(1, p1_end=90000)

# Native turns force the P9 origin near +1000. The first down at 15100
# must still be in window 1. Counts alone would allow a different shift.
offset = deepcopy(two)
turns(offset)[0].update(p1_begin=1000, p1_adv_ms=1020, p1_end=16000, p1_down_ms=15100)
turns(offset)[1].update(p1_begin=16000, p1_query_ms=16050, p1_end=25000)
later_return = dict(plan, return_ms=[16200,16300])
inconsistent = buckets(offset, (1,1), (0,2))
far_stop = deepcopy(plan)
far_stop['sides'][1]['stop_ms'] = [90000,90100]

red = sys.argv[2:] == ['--time-red']
with tempfile.TemporaryDirectory() as directory:
    conf = Path(directory,'synthetic.json')
    cmd = [sys.executable,'-IB',str(here / 'readback.py'),str(conf)]
    for case, data, evidence, valid in (
        ('15+9', two, plan, True), ('packed', packed, plan, False),
        ('250ms', short, plan, False), ('90s', late, plan, False),
        ('delayed', offset, later_return, True), ('offset', inconsistent, later_return, False),
        ('stop', sample, far_stop, False),
    ):
        conf.write_text(json.dumps(evidence))
        proc = subprocess.run(cmd, text=True, input=json.dumps(pages(data)), capture_output=True, timeout=5)
        complete = red or valid
        require(proc.returncode == int(not complete) and not proc.stderr)
        require(proc.stdout.endswith('EVIDENCE_COMPLETE\n' if complete else 'INCONCLUSIVE/RETRY_DIAG\n'))
        require(('STRUCTURE_MATCHED' in proc.stdout) == complete)
        if case in ('15+9', 'packed', '250ms', '90s') and complete:
            require('minimum_ms=11900\n' in proc.stdout)
        print(case, 'exit', proc.returncode, *proc.stdout.splitlines()[2:])
        checks += 1
if red:
    print('RED 5 impossible local timelines accepted, 2 valid controls')
    sys.exit(0)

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
test(outside)
test(disjoint, contains='STRUCTURE_MATCHED')
test(buckets(split(restored[:5], 0, 23700) + b, (2,0), (2,0)), True)
# Across a boundary, and exactly on it (both orders within ms precision).
for edge in (6000, 9000):
    cross = buckets(split(restored[:5], 0, edge) + b, (1,1), (0,2))
    cross[1]['properties']['linked'] = 1
    test(cross, True)
    cross[1]['properties']['linked'] = 0
    test(cross)
test(split(restored[:5], 0, 9000) + b, True)
test(buckets(split(restored[:5], 0, 20000) + b, (2,0), (1,1)), True)
test(buckets(two, (0,2), (0,2)))
test(buckets(two, (1,1), (0,2)))
test(buckets(two, (2,0), (1,1)))
test(two[:6] + buckets(two[6:], (2,0), (2,0)))
# elapsed_ms is sampled after the controller cut. A delayed append is
# possible, but the next transition cannot predate the previous append.
lag = deepcopy(two)
schedule(lag[:6], 0, [15500,24000])
test(lag, True)
schedule(lag[:6], 0, [21000,24000])
test(lag)
lag = deepcopy(two)
lag[1]['properties']['windowMs'] = 7000
lag[2]['properties']['windowMs'] = 17000
test(lag)
short[1]['properties']['windowMs'] = 250
test(short)
for width in (-1, None):
    broken = deepcopy(two)
    if width is None:
        del broken[2]['properties']['windowMs']
    else:
        broken[2]['properties']['windowMs'] = width
    test(broken)
# Stop can cause the last down and delayed native close. Tail generation
# 1700 ms later never extends the session or an individual bucket.
release = deepcopy(plan)
for s in release['sides']:
    s['stop_ms'] = [20500,20600]
test(restored, True, release, contains='minimum_ms=8400')
test(alter(1, p1_end=25100))
test(alter(1, p1_end=24002))
test(alter(1, p1_end=24001), True)
test(alter(0, p1_begin=200, p1_query_ms=220), True)
test(alter(0, p1_begin=4000, p1_query_ms=4050))
# A common origin must fit both contacts, even when each fits separately.
# The first needs native >= dart+15, the second native <= dart+10.
joint = deepcopy(restored)
turns(joint)[0].update(p1_down_ms=12015)
turns(joint)[1].update(p1_query_ms=17990)
test(joint, evidence=dict(plan,return_ms=[13000,13100]))
turns(joint)[1].update(p1_query_ms=17985)
test(joint, True, dict(plan,return_ms=[13000,13100]))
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
def text_pages(matrices):
    header = "rn|n|toString(uuid)|toString(timestamp, 'UTC')|event|distinct_id|forbidden|cells"
    return [header + '\n' + '\n'.join('|'.join(map(str, row)) for row in page) for page in matrices]


tables = text_pages(many)
test(projection=tables, ok=True)
# Work's native text pagination with identical retries. Never repair 15/32.
forty = text_pages(pages(sample*4))
test(projection=forty, ok=True)
test(projection=['\n'.join(forty[0].splitlines()[:16]), forty[1]])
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
