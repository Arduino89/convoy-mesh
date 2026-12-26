"""Heuristic for losing a relay: can the two clients meet one another?
A necessary overlap, with no simulation of credentials or mutual authentication.
The second calendar shifts by 'skew'. Positive = successor loses contact first.
"""
import csv
import sys
from pathlib import Path


def timelines(path):
    for line in path.read_text().splitlines():
        if line.startswith('['):
            name = line[1:].split(']')[0]
        if not line.startswith('DUTY '):
            continue
        row, timeline = line.split(' timeline=')
        f = dict(word.split('=') for word in row.split()[1:])
        steps = [((float(t[:-1]) if '.' in t else int(t[:-1])), t[-1]) for t in timeline.split()] + [(300, '-')]
        slots = [(a, b, t) for (a, t), (b, _) in zip(steps, steps[1:]) if t != '-']
        yield (name, f['successor'] == 'true', int(f['seed'])), slots


def covered(first, other, skew, lag):
    # All times in integer seconds. r refers to the first disconnection.
    # Do not extend the recorded 300 s with assumptions.
    last = -1
    count = 0
    for a, b, t in first:
        for x, y, u in other:
            if u == t:
                continue
            start = max(a, x+skew)
            stop = min(b, y+skew)
            if start + lag >= stop:
                continue
            # max(start,r)+lag < min(stop,r+45).
            low = max(skew, start+lag-44, last+1)
            high = min(255, stop-lag-1)
            count += max(0, high-low+1)
            last = max(last, high)
    return count


def report(rows):
    allslots = dict(rows)
    writer = csv.writer(sys.stdout, lineterminator='\n')
    writer.writerow('version firstSkew_s lag_s pairs returns missed'.split())
    for version in dict.fromkeys(k[0] for k in allslots):
        for skew in range(-35, 36, 5):
            for delay in (0, 2, 7):
                first = [s for (v, r, _), s in allslots.items() if v == version and r]
                other = [s for (v, r, _), s in allslots.items() if v == version and not r]
                pairs = len(first)*len(other)
                if skew < 0:
                    first, other = other, first
                n = (256-abs(skew))*pairs
                hits = sum(covered(x, y, abs(skew), delay) for x in first for y in other)
                writer.writerow((version, skew, delay, pairs, n, n-hits))


if __name__ == '__main__':
    paths = [Path(p) for p in sys.argv[1:]]
    if not paths:
        paths = [Path(__file__).with_name(p) for p in ('clock.txt', 'clockG.txt')]
    report(row for path in paths for row in timelines(path))
