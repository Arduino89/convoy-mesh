"""Compare reusing one rotating sequence with the two distinct cycles.
Only nominal schedules. Shifts here do not change either client's information.
Keep formation delay and battery measurements outside this calculation.
"""
from pathlib import Path
import csv
import sys
from pause import SEEDS, JITTER
from pairs import timelines, covered
from envelope import holes
from omission import length, missing
from trios import former, evaluate

HERE = Path(__file__).parent
PLANS = {
    # Minima before group, first scan, second scan. Jitter remains independent.
    'two': None, 'equalRest': (2,2,2), 'short': (2,1,4),
    'after6': (1,1,1,6), 'after8': (1,1,1,8), 'after10': (1,1,1,10),
    'balanced': (2,2,4), 'longer': (1,1,6), 'longest': (2,2,8),
}


def generate(role, j, plan):
    t = j[0]
    if role=='c':
        yield (t,t+24,'S')
        yield (t+24,t+40,'S')
        t+=40
    elif role=='s':
        yield (0,t,'S')
        yield (t,t+16,'G')
        yield (t+16,t+28,'S')
        yield (t+28,t+40,'S')
        t+=40
    else:
        assert role=='a'
        yield (t,t+16,'S')
        t+=16
    p,q,r,*backoff = plan or (4,4,12)
    steps = [(p,12,'G'),(q,16,'S'),(r,16,'S')]
    if role=='s':
        steps = steps[1:]+steps[:1]
    if plan is None and role=='c':
        steps = [(2,12,'G'),(2,16,'S')]
    for i, jitter in enumerate(j[1:]):
        rest,k,m = steps[i%len(steps)]
        if backoff and m=='S' and steps[(i-1)%len(steps)][2]=='S' and t>=80:
            rest = backoff[0]
        t+=rest+jitter
        if t>=300:
            break
        yield t,min(300,t+k),m
        t+=k


def masks(group, lag):
    # Bits at each possible start of an exchange within one session.
    return [tuple(sum(((1<<(b-a-lag))-1)<<a for a,b,k in x
                      if k==mode and b-a>lag) for mode in 'SG') for x in group]


def project(bits, lag):
    # For exchange at u, mark return times in [u+lag-44, u].
    assert 32<=45-lag<=64
    for step in (1,2,4,8,16,45-lag-32):
        bits |= bits>>step
    return bits


def pairs(first, other, lag):
    left,right = masks(first,lag),masks(other,lag)
    total = same = long = 0
    for skew in range(-35,36,5):
        d = abs(skew)
        hi = (1<<(256-d))-1
        x,y = (left,right) if skew>=0 else (right,left)
        for i,(u,v) in enumerate(x):
            for j,(w,z) in enumerate(y):
                ok = project(((u>>d)&z)|((v>>d)&w),lag)&hi
                missed = hi^ok
                if i==j:
                    a,b = (first,other) if skew>=0 else (other,first)
                    assert ok.bit_count()==covered(a[i],b[j],d,lag)
                total+=missed.bit_count()
                if not skew:
                    same+=missed.bit_count()
                # 45 consecutive bad return instants for this seed pair and shift.
                for h in (1,2,4,8,16,13):
                    missed &= missed>>h
                long+=int(bool(missed))
    return same,total,long


def report():
    tracks = dict(timelines(HERE/'clock.txt'))
    old = dict(former(HERE/'relay.txt'))
    tracks.update(timelines(HERE/'clockW.txt'))
    old.update(former(HERE/'relayW.txt'))
    extra = {}
    for line in (HERE/'check-seeds.txt').read_text().splitlines():
        seed,*draws = map(int,line.split())
        assert len(draws)==50 and draws[0] in (2,3) and set(draws[1:])<={0,1,2}
        extra[seed] = draws
    assert list(extra)==list(range(10000,10064)) and not set(extra)&set(SEEDS)
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('plan n scan_s offer_s starts no7plus5 no9plus2 no12250 omit0 omit7 omit7plus5 same0 all0 long0 same2 all2 long2 same7 all7 long7 trio0 trio2 trio7'.split())
    for name,plan in PLANS.items():
        for draws in (JITTER,extra):
            c,s,r = [[list(generate(k,j,plan)) for j in draws.values()] for k in 'csa']
            group = c+s
            n=len(c)
            match = {'two':'B6d','longer':'labW','after8':'B6e'}.get(name)
            if match and n==16:
                for i,seed in enumerate(SEEDS):
                    assert c[i]==tracks[match,False,seed]
                    assert s[i]==tracks[match,True,seed] and r[i]==old[match,seed]
            xs=[[(a*1000,b*1000) for a,b,k in x if k=='S'] for x in group]
            values=[name,n]
            values.extend(sum(b-a for x in group for a,b,k in x if k==mode)/len(group)
                          for mode in 'SG')
            values.append(sum(map(len,group))/len(group))
            values.extend(sum(length(holes(x,d,m,1)) for x in xs)
                          for d,m in [(7000,5000),(9000,2000),(12250,0)])
            values.extend(sum(length(missing(x,d,m)) for x in xs)
                          for d,m in [(0,0),(7000,0),(7000,5000)])
            for t in (0,2,7):
                values.extend(pairs(s,c,t))
            values.extend(evaluate(r,c,s,t)[1] if n==16 else '' for t in (0,2,7))
            w.writerow(values)
            sys.stdout.flush()


if __name__=='__main__':
    report()
