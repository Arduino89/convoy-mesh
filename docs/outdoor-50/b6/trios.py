"""Three disconnected phones, simultaneous loss. Necessary opportunities only.
Times are integer seconds. At the earliest complementary meeting, assume a
stable announcement and let the third phone hear it from that instant. Count
a full latency for the third even if its scan is already under way. No radio
or authentication is simulated here. Tie cases consider both possible orders.
"""
import csv
from pathlib import Path
import sys
from pairs import timelines

HERE = Path(__file__).parent
NEVER = 999


def former(path):
    for line in path.read_text().splitlines():
        if line.startswith('['):
            name = line[1:-1]
            continue
        row, timeline = line.split(' timeline=')
        f = dict(word.split('=') for word in row.split()[1:])
        assert line.startswith('RELAY successor=null ')
        steps = [(int(t[:-1]), t[-1]) for t in timeline.split()] + [(300, '-')]
        slots = [(a, b, t) for (a, t), (b, _) in zip(steps, steps[1:]) if t != '-']
        assert len(slots) == int(f['starts'])
        assert sum(b-a for a,b,k in slots if k=='S') == int(f['scan'])
        assert sum(b-a for a,b,k in slots if k=='G') == int(f['host'])
        yield (name,int(f['seed'])), slots


def first(windows, lag):
    # For each possible reentry time, earliest strictly usable list in [0,300).
    output = [NEVER]*301
    r = 0
    for a,b in windows:
        if a+lag >= b:
            continue
        while r+lag < b:
            output[r] = max(r,a)+lag
            r += 1
    return output


def meet(x, y, lag):
    return first(((max(a,c),min(b,d)) for a,b,k in x
                  for c,d,j in y if k != j and a < d and c < b), lag)[:256]


def evaluate(a,b,c,lag):
    bc = [[meet(x,y,lag) for y in c] for x in b]
    ab = [[meet(x,y,lag) for y in b] for x in a]
    ac = [[meet(x,y,lag) for y in c] for x in a]
    fa,fb,fc = [[first(((u,v) for u,v,k in x if k=='S'), lag)
                 for x in t] for t in (a,b,c)]
    none = all_bad = any_bad = 0
    for i,ai in enumerate(fa):
        for j,bj in enumerate(fb):
            for k,ck in enumerate(fc):
                for r,(x,y,z) in enumerate(zip(bc[j][k],ac[i][k],ab[i][j])):
                    start = min(x,y,z)
                    end = r+45
                    if start >= end:
                        none += 1
                        all_bad += 1
                        any_bad += 1
                        continue
                    u = ai[start] < end
                    v = bj[start] < end
                    w = ck[start] < end
                    if not (x==start and u or y==start and v or z==start and w):
                        all_bad += 1
                    if x==start and not u or y==start and not v or z==start and not w:
                        any_bad += 1
    return none, all_bad, any_bad


def main():
    data = dict(former(HERE/'relay.txt'))
    clients = dict(timelines(HERE/'clock.txt'))
    clients.update(timelines(HERE/'clockM.txt'))
    assert all(clients['B6c',r,s]==v for (k,r,s),v in clients.items() if k=='labM')
    out = csv.writer(sys.stdout,lineterminator='\n')
    out.writerow('relay clients lag_s returns noMeeting noPath someOrderFails'.split())
    for name,pair in (('B5','B5'),('Y','Y'),('B6a','B6a'),
                      ('labK','B6a'),('labK','labM'),('labM','labM'),('B6b','B6b'),('B6c','B6c'),('B6d','B6d'),('B6e','B6e'),('B6','B6')):
        a = [v for (k,_),v in data.items() if k==name]
        b,c = [[v for (k,p,_),v in clients.items() if k==pair and p==role]
               for role in (False,True)]
        assert len(a)==len(b)==len(c)==16
        for lag in (0,2,7):
            out.writerow((name,pair,lag,256*16**3,*evaluate(a,b,c,lag)))


if __name__ == '__main__':
    main()
