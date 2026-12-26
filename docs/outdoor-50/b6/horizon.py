"""Finite sensitivity test of ALL first-five cycle draws, not probabilities.
The 50 s or longer repeating cycle starts after at least 42 s. Its first
variable pause starts at least 17 s later. The sixth such pause is therefore
outside this 300 s model. Include draws even if the last is not needed.
"""
from itertools import product
from contrast import candidate, length, missing
from cycles import masks, project
from trios import meet
from envelope import holes
import sys
import csv


def report():
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('lo hi paths_per_role solo_ms no7plus5 no9plus2 omit7 omit7plus2 omit7plus3 pair_seconds same0 same2 same7'.split())
    for lo,hi in [(0,2),(0,1),(1,2),(0,0),(1,1)]:
        draws=list(product([2,3], *([range(lo,hi+1)]*5)))
        group=[]
        for role in 'cs':
            schedules=[]
            for j in draws:
                row=list(candidate(8,role,(*j,0,0)))
                assert row==list(candidate(8,role,(*j,2,2)))
                schedules.append(row)
            group.append(schedules)
        xs=[[(a*1000,b*1000) for a,b,k in x if k=='S'] for tracks in group for x in tracks]
        values=[lo,hi,len(draws),len(xs)*255001]
        values.extend(sum(length(holes(x,d,m)) for x in xs) for d,m in [(7000,5000),(9000,2000)])
        values.extend(sum(length(missing(x,7000,m)) for x in xs) for m in (0,2000,3000))
        values.append(256*len(draws)**2)
        for t in (0,2,7):
            a,b=[masks(g,t) for g in group]
            count=0
            for i,(u,v) in enumerate(a):
                for h,(p,q) in enumerate(b):
                    good=project((u&q)|(v&p),t)&((1<<256)-1)
                    if i==h or (i,h)==(len(draws)-1,0) or (i,h)==(0,len(draws)-1):
                        z=meet(group[0][i],group[1][h],t)
                        assert all(bool(good&(1<<k))==(z[k]<k+45) for k in range(256))
                    count+=256-good.bit_count()
            values.append(count)
        w.writerow(values)


if __name__=='__main__':
    report()
