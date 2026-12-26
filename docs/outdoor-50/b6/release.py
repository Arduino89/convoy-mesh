"""Post-guided sensitivity to a delay in every acknowledgement.
Nominal windows only. Unlike Slow on the bench, leave setup and the guided
turn alone. Each following start waits for both the rest and the release.
"""
import csv
import sys
from pause import SEEDS
from contrast import candidate, length, missing, holes, HERE
from pairs import timelines


def main():
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('floorMs points no7plus5 no9plus2 omit7 omit7plus2 omit7plus5'.split())
    series=[list(map(int,l.split())) for l in (HERE/'narrow.txt').read_text().splitlines()[:16]]
    assert [r[0] for r in series]==SEEDS
    runs=dict(timelines(HERE/'clock.txt'))
    for floor in (0,1000,1500,2000,3000,4000,4500):
        xs=[]
        for role in 'cs':
            for seed,*j in series:
                row=list(candidate(8,role,j,floor/1000))
                if floor<=1000:
                    assert row==runs['B6',role=='s',seed]
                xs.append([(round(a*1000),round(b*1000)) for a,b,k in row if k=='S'])
        values=[floor,len(xs)*255001]
        values.extend(sum(length(holes(row,d,m)) for row in xs)
                      for d,m in [(7000,5000),(9000,2000)])
        values.extend(sum(length(missing(row,7000,m)) for row in xs) for m in (0,2000,5000))
        w.writerow(values)


if __name__=='__main__':
    main()
