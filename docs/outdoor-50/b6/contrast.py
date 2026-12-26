"""Independent retry draws outside the primary set. Also vary release cost.
These are idealized schedules, not elapsed times or measurements on Android.
"""
from cycles import pairs, HERE
from shifts import JITTER
from roles import trace, SLOTS
from omission import length, missing
from envelope import holes
from pairs import timelines
from trios import former
import csv
import sys


def candidate(plan, role, draws, floor=0):
    # Constant delay in *post-guided* release only, deducted from the rest.
    t=draws[0]
    target=2 if role=='c' else 4 if role=='s' else 1
    old=trace(role,draws,'normal')
    for _ in range(target):
        a,t,k=next(old)
        yield a,t,k
    q=1
    step=int(role=='s')
    host=plan if role=='s' else 12
    while True:
        seconds = 16 if step else host
        if step==2:
            t+=max(16-host+draws[q],floor)
            q+=1
        else:
            t+=max(1,floor)
        if t>=300:
            break
        yield t,min(300,t+seconds),'S' if step else 'G'
        step=(step+1)%3
        t+=seconds


def report():
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('g n releaseFloor scan_s offer_s active_s starts no7plus5 no9plus2 no12250 omit7 omit7plus2 omit7plus3 omit7plus5 same0 all0 long0 same2 all2 long2 same7 all7 long7'.split())
    extra={}
    for line in (HERE/'check-seeds.txt').read_text().splitlines():
        seed,*draws=map(int,line.split())
        extra[seed]=draws
    cals=dict(timelines(HERE/'clock.txt'))
    cals.update(timelines(HERE/'clockZ.txt'))
    cals.update(timelines(HERE/'clockAA.txt'))
    relays=dict(former(HERE/'relay.txt'))
    relays.update(former(HERE/'relayZ.txt'))
    relays.update(former(HERE/'relayAA.txt'))
    for g in (12,10,9,8,7):
        SLOTS['off']=(2,g,1,1,16-g)
        for family, floor in [(JITTER,0),(extra,0),(JITTER,2),(JITTER,4.5)]:
            c,s=[[list(candidate(g,role,d,floor)) for d in family.values()] for role in 'cs']
            group=c+s
            if floor==0:
                for i,d in enumerate(family.values()):
                    assert list(trace('s',d,'off'))==s[i]
                    assert list(trace('c',d,'normal'))==c[i]
                    if family is JITTER and g in (12,8):
                        version='labZ' if g==12 else 'labAA'
                        seed=list(family)[i]
                        assert c[i]==cals[version,False,seed]
                        assert s[i]==cals[version,True,seed]
                        assert list(candidate(g,'a',d))==relays[version,seed]
            values=[g,len(c),floor]
            values.extend(sum(q-p for x in group for p,q,f in x if f in mode)/len(group)
                          for mode in ('S','G','SG'))
            values.append(sum(map(len,group))/len(group))
            xs=[[(int(p*1000),int(q*1000)) for p,q,f in x if f=='S'] for x in group]
            values.extend(sum(length(holes(x,d,m,1)) for x in xs)
                          for d,m in [(7000,5000),(9000,2000),(12250,0)])
            values.extend(sum(length(missing(x,7000,m)) for x in xs)
                          for m in (0,2000,3000,5000))
            for t in (0,2,7):
                values.extend(pairs(s,c,t) if not floor else ['']*3)
            w.writerow(values)
            sys.stdout.flush()


if __name__=='__main__':
    report()
