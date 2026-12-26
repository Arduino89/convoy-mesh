"""Exact nominal windows for bridge loss on the integer millisecond grid.
Use the pair's 7100 ms as a *model*, never as proof of a link. The
first client loses its relay at t=0. The other starts at delta>=0.
"""
import csv
from collections import defaultdict
from functools import lru_cache
import sys
from silence import HERE, modes


@lru_cache(maxsize=None)
def missed(first, other, low, high, lag, reserve):
    # For complementary [a,b), [c+delta,d+delta):
    # max(a,c+delta)+lag < min(b,d+delta,7100-reserve+delta).
    intervals = []
    end = 7100-reserve
    for a,b,t in first:
        if b<=low or a>=high+end or a+lag>=b:
            continue
        for c,d,u in other:
            if c>=end:
                break
            if u==t or c+lag>=min(d,end):
                continue
            left = max(low, a+lag-min(d,end)+1)
            right = min(high, b-c-lag-1)
            if left<=right:
                intervals.append((left,right))
    gaps = []
    start = low
    for a,b in sorted(intervals):
        if start<a:
            gaps.append((start,a-1))
        start = max(start,b+1)
    if start<=high:
        gaps.append((start,high))

    # Check endpoints and nearby values directly, including exact equality.
    points = {low,high}
    for lo,hi in intervals+gaps:
        for i in (-1,0,1):
            points.update([lo+i,hi+i])
    for delta in points:
        if low<=delta<=high:
            can = any(t!=u and max(a,c+delta)+lag < min(b,d+delta,end+delta)
                      for a,b,t in first if a<delta+end and b>delta
                      for c,d,u in other if c<end)
            assert can != any(x<=delta<=y for x,y in gaps)
    return sum(b-a+1 for a,b in gaps), (gaps[0][0] if gaps else '')


def report():
    tracks = defaultdict(list)
    from pairs import timelines
    for path in ('clock.txt','muted.txt'):
        for (v,r,_),seq in timelines(HERE/path):
            tracks[v,r].append(tuple((int(1000*a),int(1000*b),t) for a,b,t in seq if a<43))
    assert all(len(seq)==16 for seq in tracks.values())
    w = csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('version evidence first lagMs reserveMs points missed firstMissingMs'.split())
    for version in ('B5','Y','B6a','B6b','labQ','labS','labT','labU','labV','B6c','B6d','B6e','B6'):
        base,dark,late,tail,lead = modes(version)
        for first in (True,False):
            start = 0 if first else 1
            cases = {
                'unseen': [(start,lead*1000-1,base),(lead*1000,35000,dark)],
                'outer': [(start,10999,base),(11000,34999,'GAP4' if version=='B6' else 'GAP3' if version=='B6e' else 'GAP2' if version=='B6d' else
                           'GAP' if version=='B6c' else late if first else base),
                          (35000,35000,tail)],
                'both': [(start,24000,dark)],
            }
            for kind,parts in cases.items():
                primary = tracks[dark if kind=='both' else base,first]
                for delay,reserve in ((0,0),(1000,500),(2000,0),(2000,500),(2100,250),(3000,0)):
                    total = failures = 0
                    example = ''
                    for a,b,v in parts:
                        secondary = tracks[v,not first]
                        assert len(secondary)==16
                        for x in primary:
                            for y in secondary:
                                total += b-a+1
                                n,at = missed(x,y,a,b,delay,reserve)
                                failures += n
                                if at!='' and (example=='' or at<example):
                                    example = at
                    w.writerow([version,kind,'successor' if first else 'scanner',delay,
                                reserve,total,failures,example])


if __name__ == '__main__':
    report()
