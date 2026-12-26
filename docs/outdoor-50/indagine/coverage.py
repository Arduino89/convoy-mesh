"""Replay the published 1 s windows. Only a nominal, zero-latency check."""
import csv
import sys
from pathlib import Path

horizon = 300
seen = {}
out = csv.writer(sys.stdout, lineterminator='\n')
out.writerow(('variant', 'successor', 'seed', 'ownerSeconds', 'scanSeconds',
              'starts', 'maxNoScan', 'lostOwner', 'lostScan', 'newScanInWait'))
for line in Path(__file__).with_name('clock.txt').read_text().splitlines():
    if line.startswith('['):
        variant = line.split(']')[0][1:]
    if not line.startswith('DUTY '):
        continue
    cols, trace = line.split(' timeline=')
    fields = dict(part.split('=') for part in cols.split()[1:])
    case = fields['successor'], fields['seed']
    steps = [(int(s[:-1]), s[-1]) for s in trace.split()] + [(horizon, '-')]
    states = ['-'] * horizon
    for (a, state), (b, _) in zip(steps, steps[1:]):
        assert 0 <= a < b <= horizon and state in 'SG-'
        states[a:b] = [state] * (b - a)
    assert states.count('G') == int(fields['host'])
    assert states.count('S') == int(fields['scan'])
    assert horizon - states.count('-') == int(fields['active'])
    assert max(map(len, ''.join(states).split('S'))) == int(fields['longestNoScan'])
    assert sum(state in 'SG' for _, state in steps) == int(fields['starts'])
    assert (variant, case) not in seen
    seen[variant, case] = states
    ref = seen['B5', case]
    lost_owner = sum(a == 'G' and b != 'G' for a, b in zip(ref, states))
    lost_scan = sum(a == 'S' and b != 'S' for a, b in zip(ref, states))
    extra = sum(a == '-' and b == 'S' for a, b in zip(ref, states))
    if variant in ('Y', 'Z'):
        assert lost_owner == lost_scan == 0
        assert ref.count('G') == states.count('G')
        assert extra == states.count('S') - ref.count('S')
    out.writerow((variant, *case, fields['host'], fields['scan'], fields['starts'],
                  fields['longestNoScan'], lost_owner, lost_scan, extra))
assert set(seen) == {(v, (r, s)) for v in ['B5', 'T', 'U', 'W', 'X', 'Y', 'Z']
                     for r in ['true', 'false'] for s in ['1', '3']}
