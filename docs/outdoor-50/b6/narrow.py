"""Reduce jitter after the guided attempt, retaining its initial role and draws."""
from contrast import candidate, pairs, HERE, JITTER, length, missing
import csv
import sys
from trios import meet, former
from pairs import timelines


def report():
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('mode n active_s starts omit7_0 omit7_2 omit7_3 omit7_5 drift2 same0 all0 long0 same2 all2 long2 same7 all7 long7'.split())
    original=dict(JITTER)
    for line in (HERE/'check-seeds.txt').read_text().splitlines():
        seed,*draws=map(int,line.split())
        original[seed]=draws
    cals=dict(timelines(HERE/'clock.txt'))
    relays=dict(former(HERE/'relay.txt'))
    flips={}
    for line in (HERE/'narrow.txt').read_text().splitlines():
        seed,*draws=map(int,line.split())
        flips[seed]=draws
        assert original[seed][0]==draws[0]
    assert list(original)==list(flips)
    for mode in ('0-2','0-1','1-2','fixed0','fixed1','fixed2'):
        for family in (list(JITTER),list(original)[16:]):
            def draws(i):
                if mode=='0-2':
                    return original[i]
                lo=flips[i][0]
                if mode.startswith('fixed'):
                    return [lo]+[int(mode[-1])]*49
                return [lo]+[int(mode[0])+v for v in flips[i][1:]]
            c,s=[[list(candidate(8,role,draws(i))) for i in family] for role in 'cs']
            if mode=='0-1' and family==list(JITTER):
                for i,seed in enumerate(family):
                    assert c[i]==cals['B6',False,seed]
                    assert s[i]==cals['B6',True,seed]
                    assert list(candidate(8,'a',draws(seed)))==relays['B6',seed]
            group=c+s
            xs=[[(a*1000,b*1000) for a,b,k in x if k=='S'] for x in group]
            values=[mode,len(c),sum(b-a for x in group for a,b,k in x)/len(group),sum(map(len,group))/len(group)]
            values.extend(sum(length(missing(x,7000,m)) for x in xs) for m in (0,2000,3000,5000))
            values.append(sum(meet(a,[(q+13,r+13,k) for q,r,k in b],2)[69]>=114 for a,b in zip(c,s)))
            for d in (0,2,7):
                values.extend(pairs(s,c,d))
            w.writerow(values)
            sys.stdout.flush()


if __name__=='__main__':
    report()
