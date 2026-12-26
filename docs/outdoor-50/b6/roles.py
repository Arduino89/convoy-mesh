"""Try differing cycle lengths against a phase lock after skewed losses.
Keep the same two initial guided turns. Do not equate G with a usable beacon.
"""
from shifts import trial,PLANS,separated
from cycles import generate, pairs, HERE
from pause import JITTER
from omission import length, missing
from envelope import holes
from trios import evaluate, meet
import csv
import sys

# Number of periodic scans per offer, offer, fixed wait before and after the
# offer, minimum additional wait between scans + independent 0..2 s per wait.
SLOTS = {
    'fast':(1,8,1,1,0),
    'lean':(1,6,2,2,0),
    'normal':(2,12,1,1,4),
    'four':(3,12,1,1,3),
    'close':(3,12,0,0,5),
    'farther':(3,10,1,1,5),
    'single':(1,10,0,0,0),
}


def trace(role, j, name, offset=1):
    if name in PLANS:
        yield from trial(role, j, PLANS[name])
        return
    n,g,a,b,rest = SLOTS[name]
    if role!='s':
        offset=0
    assert offset<=n
    ref = generate(role,j,(1,1,1,8))
    for _ in range({'c':2,'s':4,'a':1}[role]):
        v,t,k=next(ref)
        yield v,t,k
    q=1
    step=offset
    while True:
        seconds = 16 if step else g
        if step==0:
            t+=a
        elif step==1:
            t+=b
        else:
            t+=rest+j[q]
            q+=1
        if t>=300:
            break
        yield t,min(300,t+seconds),'S' if step else 'G'
        step=(step+1)%(n+1)
        t+=seconds


def comparison(a,b,k):
    c,s,r=[[list(trace(role,j,p,k)) for j in JITTER.values()]
           for role,p in [('c',a),('s',b),('a','normal')]]
    group=c+s
    values=[a,b,k]
    values.extend(sum(q-p for x in group for p,q,f in x if f in mode)/len(group)
                  for mode in ('S','G','SG'))
    values.append(sum(map(len,group))/len(group))
    xs=[[(p*1000,q*1000) for p,q,f in x if f=='S'] for x in group]
    values.extend(sum(length(holes(x,d,m,1)) for x in xs)
                  for d,m in [(7000,5000),(9000,2000),(12250,0)])
    values.extend(sum(length(missing(x,7000,m)) for x in xs)
                  for m in (0,2000,3000,5000))
    values.extend(separated(c[i],s[i],scan,t)
                  for i,scan,t in ((1,False,69),(1,True,69),(-1,True,83)))
    faults=0
    common=0
    for d in range(1,30):
        misses=0
        for i in range(len(c)):
            x=meet(c[i],[(u+d,v+d,m) for u,v,m in s[i]],0)
            misses+=x[69]>=114
        faults+=misses
        if misses==len(c):
            common+=1
    values.extend([faults,common])
    for t in (0,2,7):
        values.extend(pairs(s,c,t))
    values.extend(evaluate(r,c,s,t)[1] for t in (0,2,7))
    return values


def report():
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('first second step scan_s offer_s active_s starts no7plus5 no9plus2 no12250 omit7 omit7plus2 omit7plus3 omit7plus5 blind occult budget missesAt69 commonSkews same0 all0 long0 same2 all2 long2 same7 all7 long7 trio0 trio2 trio7'.split())
    for name in ('near','far'):
        for a,b in [('normal',name),(name,'normal')]:
            w.writerow(comparison(a,b,1))
            sys.stdout.flush()
    for name in SLOTS:
        if name=='normal':
            jobs=[(name,name,1)]
        else:
            jobs=[('normal',name,k) for k in range(1,SLOTS[name][0]+1)]+[(name,'normal',1)]
        for a,b,k in jobs:
            w.writerow(comparison(a,b,k))
            sys.stdout.flush()


if __name__=='__main__':
    report()
