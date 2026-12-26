"""Redistribute integer waits, keeping offers and the nominal period fixed.

Clients lose the bridge at different times. Both can hear announcements at
t=69 measured from the first loss. Same RNG sequence in each hand-picked
d10..d13 pair, independent across the full grid of pairs in same/all.
An overlap here is necessary, never sufficient for authentication.
"""
import csv
from functools import lru_cache
import sys
from cycles import masks, project, HERE
from envelope import holes
from omission import length, missing
from pause import SEEDS
from roles import trace, SLOTS
from trios import meet


records = [list(map(int, row.split()))
           for row in (HERE/'narrow.txt').read_text().splitlines()[:16]]
assert [row[0] for row in records] == SEEDS


@lru_cache(None)
def terms(role, g, a, b):
    # g is the offer. a, b and rest precede it, scan 1 and scan 2.
    # Only the last pause has an independent extra 0 or 1 s per cycle.
    rest = 18 - g - a - b
    assert min(a, b, rest) >= 1
    SLOTS['now'] = 2, g, a, b, rest
    group = [list(trace(role, d, 'now')) for _, *d in records]
    xs = [[(start*1000, end*1000) for start, end, k in z if k == 'S']
          for z in group]
    neg = [sum(length(holes(r, d, m)) for r in xs)
           for d, m in [(7000, 5000), (9000, 2000), (12250, 0)]]
    neg += [sum(length(missing(r, 7000, m)) for r in xs) for m in (2000, 3000, 5000)]
    return group, [masks(group, d) for d in [0, 2, 7]], neg


def metrics(c, s):
    left, fields, n = terms('c', *c)
    right, other, m = terms('s', *s)
    total = [a + b for a, b in zip(n, m)]
    slots = []
    for d in range(10, 14):
        shifted = ([(a+d, b+d, k) for a, b, k in y] for y in right)
        slots.append(sum(meet(x, y, 2)[69] >= 114 for x, y in zip(left, shifted)))
    for i, lag in enumerate([0, 2, 7]):
        u, v = fields[i], other[i]
        grand = same = 0
        for skew in range(-35, 36, 5):
            d = abs(skew)
            hi = (1 << (256-d)) - 1
            x, y = (u, v) if skew >= 0 else (v, u)
            for h, offer in x:
                hh, ii = h >> d, offer >> d
                for j, k in y:
                    gap = hi & ~project((hh & k) | (ii & j), lag)
                    grand += gap.bit_count()
                    if not d:
                        same += gap.bit_count()
        total.extend([same, grand])
    return [*c, *s, *total, *slots]


def allsplits(g):
    return [(g, a, b) for a in range(1, 17-g) for b in range(1, 18-g-a)]


if __name__ == '__main__':
    w = csv.writer(sys.stdout, lineterminator='\n')
    w.writerow('gC aC bC gS aS bS n7x5 n9x2 n12 o7x2 o7x3 o7x5 same0 all0 same2 all2 same7 all7 d10 d11 d12 d13'.split())
    for c in allsplits(12):
        for s in allsplits(8):
            w.writerow(metrics(c, s))
