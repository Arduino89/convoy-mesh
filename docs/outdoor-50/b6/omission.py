"""Suppress the first matching TXT once, as in TcpRig.deliver.
The omitted callback may belong to a search too short for the list anyway.
A service-discovery window supplies only one opportunity in this model.
"""
from pathlib import Path
import csv
import sys
from sweep import schedules

P = Path(__file__).parent


def missing(xs, delay, margin):
    last = 0
    pieces = []
    for i, (_, end) in enumerate(xs):
        # For returns in [last,end) omit i. Only a later start can be used.
        at = next((a+delay for a,b in xs[i+1:] if a+delay < b), None)
        stop = min(255001, end, at+margin-45000+1 if at is not None else end)
        if last < stop:
            pieces.append((last, stop))
        last = end
    if last < 255001:
        pieces.append((last,255001))
    return pieces


def brute(xs, delay, margin, r):
    active = [(a,b) for a,b in xs if r < b]
    return not any(max(r,a)+delay < min(b,r+45000-margin) for a,b in active[1:])


def delta(ref, xs):
    return sum(max(0,min(b,d)-max(a,c)) for a,b in ref for c,d in xs)


def length(xs):
    return sum(b-a for a,b in xs)


def report():
    tracks = {k:xs for k,xs,_ in schedules(P/'clock.txt')}
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('version lagMs marginMs role returns missedMs addedVsB5 recoveredVsB5 addedVsY recoveredVsY'.split())
    for delay,margin in [(0,0),(7000,0),(7000,5000)]:
        holes = {key: missing(xs,delay,margin) for key,xs in tracks.items()}
        for key,xs in tracks.items():
            pts = set(range(0,255001,1000))
            for a,b in xs:
                for u in (b, a+delay+margin-45000):
                    pts.update(v for v in (u-1,u,u+1) if 0<=v<=255000)
            for r in pts:
                assert brute(xs,delay,margin,r) == any(a<=r<b for a,b in holes[key])
        for version in ('B5','Y','B6a','B6b','B6c','B6d','B6e','B6'):
            for role in ('scanner','successor'):
                cases = {i:x for (v,k,i),x in holes.items() if k==role and v==version}
                assert len(cases)==16
                count = sum(map(length,cases.values()))
                shifts = []
                for other in ('B5','Y'):
                    ref = {i:holes[other,role,i] for i in cases}
                    common = sum(delta(ref[i],cases[i]) for i in cases)
                    shifts.extend((count-common,sum(map(length,ref.values()))-common))
                w.writerow((version,delay,margin,role,255001*len(cases),count,*shifts))


if __name__=='__main__':
    report()
