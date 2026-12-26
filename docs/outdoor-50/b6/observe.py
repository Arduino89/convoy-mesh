"""Recompute the core before/after metrics from one private Bank receipt.
Use with replay.py --out. Never emit raw event lines or device identities.
"""
from pathlib import Path
import argparse
import hashlib
import json
import re
from replay import records, OLD


def fields(line):
    return dict(re.findall(r'\b(\w+)=(true|false|\d+)\b',line))


def observe(raw, params):
    text=raw.decode()
    assert 'clean=1 net=' in text.splitlines()[0]
    assert text.splitlines()[1].startswith('seed='+OLD+' FIELD_SQL=1 ')
    assert 'PASS seed49 012 11' in text and 'beforeLoss uninterrupted' in text
    assert text.count('CASE=')==2 and text.count('CASE=b6Back ')==1
    pos,=re.finditer(r'lossMs=\d+ successor=',text)
    body=text[pos.start():].split('teardown')[0]
    lines=re.findall(r'lossMs=(\d+) (.+)',body)
    start=fields(lines[0][1])
    assert start['successor']==str(params['B6_ROLE']=='successor').lower()
    for col,name in [('seed','SEED'),('targetMs','BACK_MS'),('lag','LAG_MS'),
                     ('afterScan','AFTER_SCAN'),('miss','MISS')]:
        assert start[col]==params['B6_'+name]
    complete=text.endswith('cleanEnd=1\ngateExit=0\n')
    if complete:
        assert 'PASS b6Back ' in text
    else:
        assert text.endswith('cleanEnd=1\ngateExit=1\n') and 'BLOCK ' in body
    scan=ready=False
    returned=stamp=None
    dials=[]
    lags={True:[],False:[]}
    stops=starts=0
    for at,line in lines[1:]:
        f=fields(line)
        if 'release' in f:
            stops+=1
            scan=ready=False
        if 'scan' in f or 'offer' in f:
            assert starts + 1 == stops == int(f['ack'])
            starts+=1
            scan='scan' in f
            ready=False
        if 'returnMs' in f:
            assert returned is None and f['private']=='1'
            returned=int(f['returnMs'])
        if 'lagMs' in f:
            late=f['late']=='true'
            assert returned is not None and int(f['lagMs'])>=int(start['lag'])
            lags[late].append(f['lagMs'])
            if not late:
                assert scan
                ready=True
        if 'dial' in f:
            assert scan and ready and f['valid']=='true' and returned is not None
            dials.append(int(at)-returned)
        if 'backMs' in f:
            assert stamp is None
            stamp=f
    if stamp is None:
        assert not complete
        return {'stage':'NO_MEASUREMENT'}
    assert returned is not None and returned>=int(start['targetMs'])
    assert stamp['invalid']==stamp['sas']==stamp['restarted']=='false'
    assert int(stamp['dials'])==len(dials)
    initial=re.findall(r'matrixBack directed=6 ms=(\d+)',body)
    moves=[int(t) for t in re.findall(r'again\d+ directed=6 ms=(\d+)',body)]
    steady=fields(lines[-1][1]).get('steadyMs','')
    peers=stamp['counts']
    if complete:
        assert stamp['kept']==stamp['fresh']=='true' and 'pairReleased' not in body
        assert peers=='222' and int(stamp['backMs'])<=45000 and len(dials)==1
        assert starts==stops==int(stamp['ack'])
        assert len(initial)==1 and int(initial[0])<=12000
        assert moves and max(moves)<=12000 and body.count('visible=6')==1+len(moves)
        assert int(steady)>=35000 and body.count('steady uninterrupted')==5
        ages=re.findall(r'bothFresh=true maxAgeMs=(\d+)',body)
        assert len(ages)==3 and max(map(int,ages))<16000 and 'bothFresh=false' not in body
        stage='COMPLETE'
    elif stamp['kept']!='true' or 'pairReleased' in body:
        stage='PAIR_LOSS'
    elif 'bothFresh=false' in body:
        stage='FRESH_GAP'
    elif stamp['lists']=='0':
        stage='NO_LIST'
    elif not dials:
        stage='STALE_OR_PENDING'
    elif peers=='110':
        stage='DIAL_ONLY'
    else:
        stage='PEERS_PARTIAL' if peers!='222' else 'POST_AUTH'
    return dict(stage=stage,returnMs=str(returned),observedMs=stamp['backMs'],peers=peers,
                lists=stamp['lists'],dials=str(len(dials)),late=str(len(lags[True])),
                firstLateMs=next(iter(lags[True]),''),firstCurrentMs=next(iter(lags[False]),''),
                dialFromReturnMs=str(dials[0]) if dials else '',matrixMs=next(iter(initial),''),
                moves=str(len(moves)),maxMoveMs=str(max(moves)) if moves else '',
                steadyMs=steady,markerChecks=str(body.count('visible=6')))


def main():
    if not __debug__:
        raise SystemExit('Python assertions must be active')
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument('batch',help='single b6Back run with bank Bank')
    cli.add_argument('directory',type=Path,help='private directory produced by replay.py')
    args=cli.parse_args()
    run=records('runs.csv','id')[args.batch]
    assert run['bank']=='Bank' and run['cases'].startswith('b6Back:')
    content=(args.directory/'summary.txt').read_bytes()
    digest=hashlib.sha256(content).hexdigest()
    assert digest==(args.directory/'summary.sha256').read_text().split()[0]
    current=observe(content,dict(k.split('=') for k in run['parameters'].split()))
    row=records('return.csv','id').get(args.batch,{'stage':'NO_MEASUREMENT'})
    original={key:row.get(key,'') for key in current}
    if digest==run['sha256']:
        assert current==original
    print(json.dumps(dict(recorded=original,replay=current),indent=2))


if __name__=='__main__':
    main()
