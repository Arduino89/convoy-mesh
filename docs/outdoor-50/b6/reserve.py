"""Sensitivity after losing one discoverable announcement AND 7 s of list delay.
The launch, release, negotiation and authorization costs are absent. One
delay per entry, independent draws reused at each transition for fair inputs.
"""
from cycles import generate, pairs, HERE
from pause import JITTER
from omission import length, missing
from envelope import holes
from trios import evaluate
import csv
import sys

# A round starts by offering once. Each element (duration, minimum rest
# before this step) uses 0..2 s jitter on the rest. None means no rest,
# after successful release. 'ref' uses the measured B6 schedule.
CASES = {
    'ref': None,
    'fixed': [(12,1),(16,1),(16,1)],
    'fixed2': [(12,2),(16,2),(16,2)],
    'ten': [(10,1),(16,1),(16,2)],
    'fourteen': [(10,2),(14,2),(14,2)],
    'three4': [(12,None),(16,None),(16,4),(16,4)],
    'three5': [(12,None),(16,None),(16,5),(16,5)],
    'three6': [(12,None),(16,None),(16,6),(16,6)],
    'ten6': [(10,None),(16,None),(16,6),(16,6)],
    'four': [(12,1),(16,1),(16,1),(16,12),(16,1)],
    'four5': [(12,None),(16,None),(16,5),(16,8),(16,5)],
    'four4': [(12,None),(16,None),(16,4),(16,9),(16,4)],
}


def simulate(role,j,plan,offset=None):
    ref = generate(role,j,(1,1,1,8))
    if plan is None:
        yield from ref
        return
    guides = {'c':2,'s':4,'a':1}
    for _ in range(guides[role]):
        a,t,k = next(ref)
        yield a,t,k
    q=1
    step=(offset or 1) if role=='s' else 0
    while True:
        seconds, rest = plan[step]
        if rest is not None:
            t+=rest+j[q]
            q+=1
        if t>=300:
            break
        yield t,min(300,t+seconds),'S' if step else 'G'
        step=(step+1)%len(plan)
        t+=seconds


def report():
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('plan scan_s offer_s active_s starts no7plus5 no9plus2 no12250 omit7 omit7plus2 omit7plus3 omit7plus5 same0 all0 long0 same2 all2 long2 same7 all7 long7 trio0 trio2 trio7'.split())
    for name in list(CASES)+['other-'+n for n in CASES if n.startswith(('three','four4','four5','ten6'))]:
        plan = CASES[name.split('-')[-1]]
        offset = 2 if name.startswith('other-') else 1
        c,s,r=[[list(simulate(role,j,plan,offset)) for j in JITTER.values()] for role in 'csa']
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
        for t in (0,2,7):
            values.extend(pairs(s,c,t))
        values.extend(evaluate(r,c,s,t)[1] for t in (0,2,7))
        w.writerow(values)
        sys.stdout.flush()


if __name__=='__main__':
    report()
