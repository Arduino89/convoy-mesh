"""Exact discrete interval union on 0..255000 ms, including both endpoints.

Model only. The advertisement is available on every scan. Reserve is time
after the first positive list, not part of the list latency. 'need=2' asks
for a second timely window if the first usable one yields no advertisement.
"""
import csv
from collections import Counter
import sys
from pathlib import Path
from sweep import schedules, uncover


def holes(slots, lag, reserve, need=1):
    events = Counter({0: 0, 255001: 0})
    for a, b in slots:
        if b-a <= lag or lag + reserve >= 45000:
            continue
        # max(a,r)+lag < min(b,r+45000-reserve)
        lo = max(0, a+lag+reserve-45000+1)
        hi = min(255001, b-lag)
        if lo < hi:
            events[lo] += 1
            events[hi] -= 1
    prev = depth = 0
    for t, delta in sorted(events.items()):
        if t > prev and depth < need:
            yield prev, t
        prev, depth = t, depth+delta
    assert depth == 0


def measure(path):
    w = csv.writer(sys.stdout, lineterminator='\n')
    w.writerow('version lag_ms reserve_ms need schedules returns missed_ms firstRole firstSeed firstReturn_ms'.split())
    samples = list(schedules(path))
    for label in ('B5', 'Y', 'B6a', 'B6b','B6c','B6d','B6e','B6'):
        series = [(k, s) for k, s, _ in samples if k[0] == label]
        assert len(series) == 32
        for lag, reserve, need in (
            (0, 0, 1), (6001, 0, 1), (7000, 0, 1),
            (7000, 5000, 1), (9000, 2000, 1),
            (10000, 1000, 1), (12000, 0, 1), (12250, 0, 1), (7000, 0, 2),
        ):
            n = 0
            first = None
            for (_, role, seed), slots in series:
                gaps = list(holes(slots, lag, reserve, need))
                if need == 1:
                    # Cross-check at every edge ± 1 ms and at every full second.
                    pts = set(range(0, 255001, 1000))
                    for a, b in slots:
                        for x in (a+lag+reserve-45000, b-lag):
                            pts.update(i for i in (x-1, x, x+1) if 0 <= i <= 255000)
                    assert set(uncover(slots, lag, reserve, pts)) == {
                        r for r in pts if any(x <= r < y for x, y in gaps)}
                n += sum(y-x for x, y in gaps)
                if first is None and gaps:
                    first = (role, seed, gaps[0][0])
            w.writerow((label, lag, reserve, need, len(series), 255001*len(series), n,
                        *(first or ('', '', ''))))


if __name__ == '__main__':
    measure(Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).with_name('clock.txt'))
