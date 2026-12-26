"""Sensitivity of the successor's empty-window pauses. This is a calendar model.
Move the first search by x seconds and the next by y. For 'once', only the
first rest changes. For 'first', the next offer stays in place. For 'each',
repeat the redistribution every cycle. The other client's schedule is fixed.
"""
import csv
from pathlib import Path
import sys
from envelope import holes
from pairs import covered, timelines

HERE = Path(__file__).parent
SEEDS = [1,3,2,4,5,7,9,13,22,42,63,137,313,997,2026,99991]
JITTER = dict(zip(SEEDS, [list(map(int, row.split())) for row in
                           (HERE/'jitter.txt').read_text().splitlines()]))


def generate(mode, x, y, role, seed, floor=0):
    j = JITTER[seed]
    t = j[0]
    if role:
        yield (0,t,'S')
    yield (t,t+24,'G' if role else 'S')
    yield (t+24,t+40,'S')
    t += 40
    ordinary = [(4,16,'S'), (12,16,'S'), (4,12,'G')]
    steps = ([(4-x,16,'S'), (12+x-y,16,'S'), (4+y,12,'G')] if role
             else [(2,16,'G'), (2,12,'S')])
    for i in range(1,len(j)):
        if role and ((mode=='first' and i==4) or (mode=='once' and i==2)):
            steps = ordinary
        pause, duration, k = steps[(i-1)%len(steps)]
        t += max(floor, pause+j[i])
        if t>=300:
            break
        yield t, min(300,t+duration), k
        t += duration


def missed(slots, need):
    windows = [(int(a*1000),int(b*1000)) for a,b,k in slots if k=='S']
    return sum(b-a for a,b in holes(windows,7000,5000,need))


def test(mode, x, y):
    scanners = [list(generate(mode,0,0,False,s)) for s in SEEDS]
    successors = [list(generate(mode,x,y,True,s)) for s in SEEDS]
    if mode=='base' or (mode=='first' and (x,y)==(4,0)):
        label = 'B6a' if mode=='base' else 'labI'
        file = 'clock.txt' if mode=='base' else 'clockI.txt'
        orig = {k[1:]:s for k,s in timelines(HERE/file) if k[0]==label}
        for i,s in enumerate(SEEDS):
            assert scanners[i]==orig[False,s] and successors[i]==orig[True,s], s
    # r=10, seed=3. Omit the first TXT opportunity after return.
    lists = [max(a,10)+7 for a,b,k in successors[1] if k=='S' and max(a,10)<b]
    # This row only uses windows long enough for the positive list.
    assert lists[1] < next(b for a,b,k in successors[1] if k=='S' and a==lists[1]-7)
    out = [mode,x,y,sum(b-a for s in successors for a,b,k in s)/16,
           sum(map(len,successors))/16,lists[1]-10,
           sum(missed(s,1) for s in successors),sum(missed(s,2) for s in successors),
           sum(missed(generate(mode,x,y,True,s,4.5),1) for s in SEEDS)]
    for lag in (0,2,7):
        counts = {}
        for skew in range(-35,36,5):
            a,b = (scanners,successors) if skew<0 else (successors,scanners)
            n = sum(covered(u,v,abs(skew),lag) for u in a for v in b)
            counts[skew] = (256-abs(skew))*256 - n
        out.extend((sum(counts.values()),counts[0],counts[20],counts[-20]))
    return out


if __name__ == '__main__':
    w = csv.writer(sys.stdout, lineterminator='\n')
    w.writerow('mode x_s y_s activeMean_s startsMean secondList_s miss1_ms miss2_ms floor4500_ms'.split() +
               [f'{k}Lag{d}' for d in (0,2,7) for k in ('all','same','s20','c20')])
    w.writerow(test('base',0,0))
    for mode in ('each','first','once'):
        for x in range(1,5):
            for y in (range(x+1) if mode!='once' else [0]):
                w.writerow(test(mode,x,y))
