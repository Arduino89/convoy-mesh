"""Can two survivors see each other within 7.1 s of the later loss?
Nominal overlap only. No time for TCP, authentication, Android or teardown.
unseen = prompt loss followed by silence of the whole relay for skew seconds.
outer = relay stays responsive after a confirmed peer drop for skew seconds.
both = both clients notice late, each after 11..35 s (difference 0..24).
"""
import csv
from collections import defaultdict
from pathlib import Path
import sys
from pairs import timelines

HERE = Path(__file__).parent


def modes(version):
    if version=='B6c':
        return 'B6c','DARK','LATE','TAIL',11
    if version=='labV':
        return 'B6b','DARK','LATE','TAIL',11
    base = 'B6b' if version.startswith('lab') else version
    dark = {'labQ':'LABS','labS':'LABS','labT':'LABT','labU':'LABU',
            'B6d':'DARK2','B6e':'DARK3','B6':'DARK4'}.get(version,base)
    late = {'B6d':'LATE2','B6e':'LATE3','B6':'LATE4','labU':'NOTICED'}.get(version,'PRIOR' if base=='B6b' else base)
    tail = {'B6d':'TAIL2','B6e':'TAIL3','B6':'TAIL4','labU':'SWAP','labT':'END','labS':'END'}.get(version,'AGED')
    trigger = 16 if version=='labQ' else 11
    return base,dark,late,tail,trigger


def report():
    tracks = defaultdict(list)
    for path in ('clock.txt','muted.txt'):
        for (v,r,_),seq in timelines(HERE/path):
            tracks[v,r].append(seq)
    assert all(len(seq)==16 for seq in tracks.values())
    w = csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('version evidence first lag_s combinations noListBy7100 at30to35 noListAt30to35'.split())
    for version in ('B5','Y','B6a','B6b','labQ','labS','labT','labU','labV','B6c','B6d','B6e','B6'):
        base,dark,late,tail,trigger = modes(version)
        for first in (False,True):
            for kind in ('unseen','outer','both'):
                early = tracks[dark if kind=='both' else base, first]
                for delay in (0,1,2,3):
                    count = missed = at30 = missed30 = 0
                    for skew in range(0 if first else 1,25 if kind=='both' else 36):
                        v = base
                        if kind=='both' or kind=='unseen' and skew>=trigger:
                            v = dark
                        if kind=='outer' and 11<=skew<35 and version in ('B6c','B6d','B6e','B6'):
                            v = {'B6c':'GAP','B6d':'GAP2','B6e':'GAP3','B6':'GAP4'}[version]
                        elif kind=='outer' and 11<=skew<35 and first:
                            v = late
                        if kind=='outer' and skew==35:
                            v = tail
                        later = tracks[v,not first]
                        assert len(later)==16
                        end = skew + 7.1
                        for x in early:
                            for y in later:
                                found = any(max(a,c+skew) + delay < min(b,d+skew,end)
                                    for a,b,t in x if b>skew and a<end
                                    for c,d,u in y if c<7.1 and t!=u)
                                count += 1
                                missed += int(not found)
                                if skew>=30:
                                    at30 += 1
                                    missed30 += int(not found)
                    w.writerow([version,kind,'successor' if first else 'scanner',delay,
                                count,missed,at30,missed30])


if __name__ == '__main__':
    report()
