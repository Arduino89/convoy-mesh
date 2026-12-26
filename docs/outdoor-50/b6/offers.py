"""Keep two 16 s searches, no extra session or timer. Vary only the
duration of one client's offer and the gap between its two searches.
One random pause per round. Intervals include only nominal time.
"""
from roles import comparison, SLOTS
import csv
import sys


def report():
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('first second step scan_s offer_s active_s starts no7plus5 no9plus2 no12250 omit7 omit7plus2 omit7plus3 omit7plus5 blind occult budget missesAt69 commonSkews same0 all0 long0 same2 all2 long2 same7 all7 long7 trio0 trio2 trio7'.split())
    for g in (12,10,9,8,7):
        for rest in sorted(set([4,16-g,15-g])):
            name='g'+str(g)+'r'+str(rest)
            SLOTS[name]=(2,g,1,1,rest)
            for a,b in [('normal',name),(name,'normal')]:
                w.writerow(comparison(a,b,1))
                sys.stdout.flush()


if __name__=='__main__':
    report()
