"""Compare ordinary turns, preserving exactly the initial rendezvous.
The successor and the former relay repeat three steps. The other client
alternates two. A slower two-step turn can drift out of phase. Compare
resting longer once on each three-step turn, including misses and cost.
"""
import csv
import sys
from pause import JITTER, SEEDS, HERE
from pairs import timelines, covered
from envelope import holes
from trios import evaluate, former


def calendar(role, seed, g, n, p, q, wait):
    j=JITTER[seed]
    t=j[0]
    if role=='c':
        yield (t,t+24,'S')
        yield (t+24,t+40,'S')
        t+=40
        cycle=[(p,g,'G'),(q,n,'S')]
    else:
        cycle=[(4,16,'S'),(wait,16,'S'),(4,12,'G')]
        if role=='s':
            yield (0,t,'S')
            yield (t,t+16,'G')
            yield (t+16,t+28,'S')
            yield (t+28,t+40,'S')
            t+=40
        else:
            assert role=='a'
            yield (t,t+16,'S')
            t+=16
            cycle=[cycle[-1],*cycle[:-1]]
    for i in range(1,len(j)):
        rest,k,m=cycle[(i-1)%len(cycle)]
        t+=rest+j[i]
        if t>=300:
            break
        yield t,min(300,t+k),m
        t+=k


def deficit(xs, lag, reserve, required=1):
    return sum(b-a for x in xs for a,b in holes(
        [(u*1000,v*1000) for u,v,k in x if k=='S'],lag,reserve,required))


def report():
    tracks=dict(timelines(HERE/'clock.txt'))
    old=dict(former(HERE/'relay.txt'))
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('offer scan pauseG pauseS rest scan_s host_s starts no7plus5 no9plus2 no12 miss2_7plus5 simultaneous0 all0 all2 all7 trio0 trio2 trio7'.split())
    for plan in [(16,12,2,2,12),(12,16,2,2,12),(14,16,1,1,12),
                 (16,16,2,2,12),(16,16,2,2,20),(14,16,2,2,16),
                 (16,16,1,1,16),(16,16,2,1,18),(16,16,1,2,18),
                 (14,16,3,3,20),(12,16,4,4,20)]:
        c,s,r=[[list(calendar(role,i,*plan)) for i in SEEDS] for role in 'csa']
        if plan in ((16,12,2,2,12),(12,16,2,2,12)):
            version = 'B6c' if plan[0]==16 else 'B6d'
            assert c==[tracks[version,False,i] for i in SEEDS]
            assert s==[tracks[version,True,i] for i in SEEDS]
            assert r==[old[version,i] for i in SEEDS]
        out=list(plan)
        out.extend(sum(b-a for x in c+s for a,b,k in x if k==mode)/32 for mode in ('S','G'))
        out.append(sum(map(len,c+s))/32)
        out.extend(deficit(c+s,*args) for args in [(7000,5000),(9000,2000),(12000,0),(7000,5000,2)])
        for lag in (0,2,7):
            lost=[]
            for skew in range(-35,36,5):
                x,y=(s,c) if skew>=0 else (c,s)
                lost.append((256-abs(skew))*256-sum(covered(a,b,abs(skew),lag) for a in x for b in y))
            if lag==0:
                out.append(lost[7])
            out.append(sum(lost))
        out.extend(evaluate(r,c,s,lag)[1] for lag in (0,2,7))
        w.writerow(out)


if __name__=='__main__':
    report()
