"""Compare the first trials with selected sequential reruns, never replacing them."""
import csv
from pathlib import Path
import sys
from replay import records

SERIES = 'Six Seven Delay Early Mirror End Gap Long Miss After'.split()
APPS = ['B5','Y','B6']


def plan():
    by_case = records('compare.csv','case')
    for rank,k in enumerate(SERIES):
        row = by_case[k]
        pos=rank%3
        for seq,app in enumerate(APPS[pos:]+APPS[:pos]):
            key=row[app+'Id']
            yield 1+rank*3+seq,k,app,key,key+'Replay'


def results():
    launches=records('runs.csv','id')
    data=records('return.csv','id')
    for order,k,app,one,two in plan():
        a,b=launches[one],launches[two]
        assert a['bank']==b['bank']=='Bank'
        assert a['app']==b['app']==app
        assert all(a[t]==b[t] for t in ('cases','parameters','leadMs','rxMs'))
        assert a['sha256']!=b['sha256']
        x,y=data[one],data[two]
        yield [order,k,app,one,x['returnMs'],x['stage'],x['observedMs'],two,y['returnMs'],
               y['stage'],y['observedMs'],y['dialFromReturnMs'],y['peers'],y['matrixMs'],
               y['moves'],y['maxMoveMs'],y['steadyMs']]


if __name__=='__main__':
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow('order case app firstId firstReturnMs firstStage firstObservedMs replayId replayReturnMs replayStage replayObservedMs dialMs peers matrixMs moves maxMoveMs steadyMs'.split())
    w.writerows(results())
