"""Calendar replay in ms. S means listening, G offering and - released.
No model of authentication, overlap of credentials, failures or Android RF.
"""
import csv
import sys
from pathlib import Path


def schedules(path, label='DUTY'):
    for line in path.read_text().splitlines():
        if line.startswith('['):
            name = line[1:].split(']')[0]
        if not line.startswith(label+' '):
            continue
        row, timeline = line.split(' timeline=')
        f = dict(word.split('=') for word in row.split()[1:])
        steps = [((float(t[:-1]) if '.' in t else int(t[:-1])), t[-1]) for t in timeline.split()] + [(300, '-')]
        slots = []
        busy = {'G': 0, 'S': 0, '-': 0}
        for (a, s), (b, _) in zip(steps, steps[1:]):
            assert 0 <= a < b <= 300 and s in busy
            busy[s] += b-a
            if s == 'S':
                slots.append((int(1000*a), int(1000*b)))
        scans, offers = busy['S'], busy['G']
        starts = sum(s in 'SG' for _, s in steps)
        assert [float(f[k]) for k in ('scan', 'host', 'active', 'starts')] == [
            scans, offers, scans+offers, starts]
        if label == 'RELAY':
            assert f['successor']=='null'
            role = 'former'
        else:
            assert f['successor'] in ('true','false')
            role = 'successor' if f['successor']=='true' else 'scanner'
        yield (name, role, int(f['seed'])), slots, (scans, offers, starts, 300-scans-offers)


def uncover(slots, lag, reserve=0, returns=range(0, 255001, 1000)):
    # A dial can outlive discovery. Reserve applies only to the 45 s deadline.
    return [r for r in returns if not any(
        max(a, r) + lag < min(b, r + 45000 - reserve) for a, b in slots)]


def replay(paths):
    writer = csv.writer(sys.stdout, lineterminator='\n')
    writer.writerow('version role seed scan_s offer_s starts idle_s d0 d6001 d7000 d7000_plus2 d7000_plus5 d9000_plus2'.split())
    orig = {}
    seen = set()
    for path in paths:
        for key, slots, cost in schedules(path):
            if key[0] not in ('B5', 'Y', 'B6a', 'B6b','B6c','B6d','B6e','B6'):
                continue
            assert key not in seen
            seen.add(key)
            misses = [len(uncover(slots, *p)) for p in (
                (0,), (6001,), (7000,), (7000, 2000), (7000, 5000), (9000, 2000))]
            if key[2] in (1, 3):
                orig.setdefault(key[0], []).append(misses[1])
            writer.writerow((*key, *cost, *misses))
    assert sum(orig['B5']) == 595 and orig['Y'] == [0, 6, 4, 43]


if __name__ == '__main__':
    here = Path(__file__).parent
    replay([Path(arg) for arg in sys.argv[1:]] or
           [here / 'clock.txt'])
