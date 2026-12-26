"""Could the longer offer be reduced too? Nominal seconds, no battery data.
Same initial turn, two 16 s scans, 50..51 s cycle, unchanged random draws.
Vary scanner offers, transferring the difference to or from the pause.
"""
from roles import SLOTS, trace
from contrast import candidate, length, missing, pairs, HERE
from envelope import holes
from trios import meet
from pause import SEEDS
import csv
import sys


def main():
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('offerC offerS scan_s host_s active_s starts no7plus5 omit7plus2 same0 all0 long0 same2 all2 long2 same7 all7 long7 skew10_d2 skew11_d2 skew12_d2 skew13_d2'.split())
    series=[list(map(int,l.split())) for l in (HERE/'narrow.txt').read_text().splitlines()[:16]]
    assert [r[0] for r in series]==SEEDS
    for g in (16,15,14,13,12,11,10,9,8):
        SLOTS['measured']=2,g,1,1,16-g
        c=[list(trace('c',j,'measured')) for _,*j in series]
        s=[list(candidate(8,'s',j)) for _,*j in series]
        if g==12:
            assert c==[list(candidate(8,'c',j)) for _,*j in series]
        group=c+s
        values=[g,8]
        values.extend(sum(q-p for row in group for p,q,k in row if k in m)/32
                      for m in ['S','G','SG'])
        values.append(sum(map(len,group))/32)
        xs=[[(a*1000,b*1000) for a,b,k in x if k=='S'] for x in group]
        values.extend([sum(length(holes(row,7000,5000)) for row in xs),
                       sum(length(missing(row,7000,2000)) for row in xs)])
        for d in (0,2,7):
            values.extend(pairs(s,c,d))
        for shift in range(10,14):
            shifted=([ (a+shift,b+shift,k) for a,b,k in y ] for y in s)
            values.append(sum(meet(x,y,2)[69]>=114 for x,y in zip(c,shifted)))
        w.writerow(values)


if __name__=='__main__':
    main()
