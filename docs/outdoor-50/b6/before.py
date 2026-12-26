"""Requested operations before the same absolute reentry target.
No inference about real RF, cleanup completion, battery or physical beaconing.
"""
import csv
from collections import defaultdict, Counter
from pathlib import Path
import sys

HERE = Path(__file__).parent


def read(name):
    with (HERE/(name+'.csv')).open() as f:
        yield from csv.DictReader(f)


def exposure(events, end):
    prev = 0
    mode = 'other'
    total = Counter()
    starts = Counter()
    for x in events:
        t, op = int(x['elapsedMs']),x['event']
        if t>=end:
            break
        assert t>=prev and op in ('stop','scan','offer')
        total[mode]+=t-prev
        prev=t
        mode='other' if op=='stop' else op
        if mode!='other':
            starts[mode]+=1
    total[mode]+=end-prev
    assert sum(total.values())==end
    return (total['scan'], total['offer'], total['other'],
            starts['scan'], starts['offer'])


def report():
    events = defaultdict(list)
    for x in read('timeline'):
        events[x['id']].append(x)
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('case app id requestedMs observedMs searchMs offerMs otherMs searches offers'.split())
    for y in read('compare'):
        if y['anchor']!='elapsed':
            continue
        for k in y:
            if k.endswith('Id'):
                version=k[:-2]
                tag=y[k]
                end=int(y['targetMs'])
                observed=int(y[version+'ReturnMs'])
                assert end<=observed
                w.writerow([y['case'],version,tag,end,observed,*exposure(events[tag],end)])


if __name__=='__main__':
    report()
