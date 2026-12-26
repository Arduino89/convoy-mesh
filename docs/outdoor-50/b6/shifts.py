"""Compare one jitter draw per round to independent rests. The second
client joins the same cycle at the first scan. Keep 16 s searches."""
from cycles import generate, pairs, HERE
from pause import JITTER
from omission import length, missing
from envelope import holes
from trios import evaluate, meet
import csv
import sys

# Seconds of offer, pause before each step, the only random pause.
PLANS = {
    'base': None,
    'all2': (12,(2,2,2),2),
    'short': (12,(1,1,4),2),
    'lead': (12,(1,1,4),0),
    'one': (12,(1,1,3),2),
    'idle': (12,(1,1,5),2),
    'ten': (10,(2,2,3),2),
    'even': (10,(2,3,3),0),
    'eight': (8,(2,3,4),2),
    'near': (10,(1,1,5),2),
    'far': (10,(1,1,6),2),
}


def trial(role,j,plan):
    ref = generate(role,j,(1,1,1,8))
    if plan is None:
        yield from ref
        return
    guides = {'c':2,'s':4,'a':1}
    for _ in range(guides[role]):
        a,t,k = next(ref)
        yield a,t,k
    q=1
    step=int(role=='s')
    host,rest,shift=plan
    while True:
        seconds = 16 if step else host
        t+=rest[step]
        if step==shift:
            t+=j[q]
            q+=1
        if t>=300:
            break
        yield t,min(300,t+seconds),'S' if step else 'G'
        step=(step+1)%3
        t+=seconds


def separated(c,s,scannerFirst,back):
    earlier,later=(c,s) if scannerFirst else (s,c)
    delayed=[(a+20,b+20,k) for a,b,k in later]
    return meet(earlier,delayed,0)[back]-back


def report():
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('plan scan_s offer_s active_s starts no7plus5 no9plus2 no12250 omit7 omit7plus2 omit7plus3 omit7plus5 blind occult budget same0 all0 long0 same2 all2 long2 same7 all7 long7 trio0 trio2 trio7'.split())
    for name,plan in PLANS.items():
        c,s,r=[[list(trial(role,j,plan)) for j in JITTER.values()] for role in 'csa']
        group=c+s
        values=[name]
        values.extend(sum(b-a for x in group for a,b,k in x if k in mode)/len(group)
                      for mode in ('S','G','SG'))
        values.append(sum(map(len,group))/len(group))
        xs=[[(a*1000,b*1000) for a,b,k in x if k=='S'] for x in group]
        values.extend(sum(length(holes(x,d,m,1)) for x in xs)
                      for d,m in [(7000,5000),(9000,2000),(12250,0)])
        values.extend(sum(length(missing(x,7000,m)) for x in xs)
                      for m in (0,2000,3000,5000))
        values.extend(separated(c[i],s[i],scan,t)
                      for i,scan,t in ((1,False,69),(1,True,69),(-1,True,83)))
        for t in (0,2,7):
            values.extend(pairs(s,c,t))
        values.extend(evaluate(r,c,s,t)[1] for t in (0,2,7))
        w.writerow(values)
        sys.stdout.flush()


if __name__=='__main__':
    report()
