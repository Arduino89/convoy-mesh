"""Verify the compact receipts and print decision times. No app or network."""
import csv
import re
from collections import defaultdict
from pathlib import Path

here = Path(__file__).parent
if not __debug__:
    raise RuntimeError("Run without -O")


def rows(name):
    with (here / (name + '.csv')).open(encoding='utf-8', newline='') as f:
        return list(csv.DictReader(f))


def index(name, key='id'):
    table = rows(name)
    keyed = {r[key]: r for r in table}
    assert len(keyed) == len(table)
    return keyed


runs, measures, trees = index('runs'), index('measures'), index('trees', 'variant')
events = defaultdict(list)
for row in rows('times'):
    assert row['id'] in runs
    events[row['id']].append((int(row['tMs']) if row['tMs'] else None, row['observation']))
assert set(runs) == set(measures)
for r in trees.values():
    for path in r['orderedPatches'].split():
        assert (here / path).is_file()
    for col in ['parent', 'expectedTree', 'appTree']:
        assert re.fullmatch('[a-f0-9]{40}', r[col])
for tag, r in runs.items():
    m = measures[tag]
    assert r['app'] in trees and r['bank'] in trees
    assert re.fullmatch('[a-f0-9]{64}', r['localSummarySha256'])
    assert r['exit'] in ('0', '1')
    assert (r['exit'] == '0') == (m['verdict'] == 'PASS'), tag
    if r['exit'] == '1':
        assert m['verdict'].startswith('BLOCK-'), tag
        continue
    n = int(m['changes'])
    assert n >= 7 and int(m['worstChangeMs']) <= 12000, tag
    assert int(m['stableCompletedMs']) >= (310000 if 'WATCH_310=1' in r['environment'] else 35000)
    assert m['rotations'] == '0'
    assert int(m['maps' + m['targetDirections']]) >= n + 1
    if r['spec'].startswith('b5Edge'):
        assert int(m['firstSixMs']) <= 12000
    else:
        assert int(m['backMs']) <= 45000
        assert m['sasOnReturn'] == 'false' and int(m['matrixBackMs']) <= 12000
        if r['bank'] not in ('Apart', 'Islands'):
            assert m['pairKept'] == m['freshToReturn'] == 'true'


def one(tag, prefix):
    found, = [t for t, s in events[tag] if s.startswith(prefix)]
    return found


# Distinguish the logged approval marker from the stopwatch used by firstSix.
tag = 'longKeep'
start = one(tag, 'firstSixMs=') - int(measures[tag]['firstSixMs'])
assert abs(start - one(tag, 'finalApproval ')) <= 1
lost, = [t for t, s in events[tag] if 'closeLink prior=members=4 peers=2 sockets=2 rotations=1' in s]
closed = [t for t, s in events[tag] if t and t >= lost and 'closeLink prior=' in s]
restored = [t for t, s in events[tag] if t and t > lost and 'receive members=4 peers=2' in s]
assert len(closed) == len(restored) == 3
assert measures[tag]['verdict'] == 'BLOCK-changed35'
assert measures[tag]['changes'] == '34'
assert all(measures[t]['verdict'] == 'PASS' for t in ('longLeave', 'longDrop'))
print('longKeep approval-to-cut / last-close / last-peer ms', lost - start,
      max(closed) - lost, max(restored) - lost)
for name in ['end', 'early', 'mirror', 'gap', 'apart', 'islands']:
    cases = [name + v for v in 'BXZY']
    assert len({(runs[k]['bank'], runs[k]['spec'], runs[k]['environment']) for k in cases}) == 1
    ref, x, z, y = [measures[k] for k in cases]
    if name not in ('apart', 'islands'):
        assert ref['verdict'] == 'BLOCK-back' and ref['newScans'] == ref['dials'] == '0'
    else:
        assert ref['verdict'] == 'PASS'
    assert x['verdict'] == z['verdict'] == y['verdict'] == 'PASS'
    print(name, 'B5 / X / Z / Y ms', *(m['backMs'] if m['verdict'] == 'PASS'
          else m['verdict'] for m in (ref, x, z, y)), 'Y movement ms', y['matrixBackMs'])
for v in 'YZ':
    ordinary, late = 'gap' + v, 'delay' + v
    assert runs[ordinary]['environment'] == runs[late]['environment']
    assert runs[ordinary]['app'] == runs[late]['app'] == v
    assert runs[ordinary]['spec'] == runs[late]['spec']
    assert runs[late]['bank'] == 'Late'
    assert measures[ordinary]['verdict'] == 'PASS'
    assert measures[late]['verdict'] == ('PASS' if v == 'Y' else 'BLOCK-back')
    assert measures[late]['dials'] == measures[late]['newScans'] == '1'
    assert any(s == 'postponed=1 delivered=1' for _, s in events[late])
    print(v, 'normal / late', *(measures[k]['verdict'] for k in (ordinary, late)),
          [s for _, s in events[late] if s.startswith(('listDelayMs=', 'postponed='))])
early = measures['delayEarlyY']
assert runs['earlyY']['environment'] == runs['delayEarlyY']['environment']
assert early['verdict'] == 'BLOCK-back' and early['pairKept'] == early['freshToReturn'] == 'true'
assert early['newScans'] == early['dials'] == '1'
assert any('BLOCK stage=back present=211' in s for _, s in events['delayEarlyY'])
for k in ('delayEarlyY', 'delayY', 'delayZ'):
    ev = events[k]
    returned = one(k, 'outsideMs=')
    scans, = [t for t, s in ev if t and t >= returned and s.endswith(' discoverPeers')]
    dial, = [t for t, s in ev if t and t >= returned and s.endswith(' connectPeer')]
    delayed, = [int(s.split('=')[1]) for _, s in ev if s.startswith('listDelayMs=')]
    assert delayed >= 6000 and dial - scans >= delayed
    print(k, 'relative scan / dial / peer list lag ms', scans-returned, dial-returned, delayed)
print('consistent summaries', len(runs), 'BLOCK', sum(int(r['exit']) for r in runs.values()))
