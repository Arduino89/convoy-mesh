"""Reduce one field50 receipt to counts, durations and assertions. No payloads."""
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
from repeat import APP, OLD, SOURCE, CONTROLS, settings, git
from before import exposure
from observe import observe, fields

BASE = '70038abd4cf1da7b899f02537418e6ef52e3128d'


def values(text, regex):
    return [int(x) for x in re.findall(regex, text)]


def one(text, regex):
    t, = values(text, regex)
    return t


def controls(text):
    cases = re.findall(r'^PASS (\w+) ',text,re.M)
    assert cases==['seed49']+[s.split(':')[0] for s in CONTROLS]
    assert 'lostClient uninterrupted' in text and 'fenced explicitOnly=1' in text
    assert 'blocked=2 confirmed=1 same=true overlap=false' in text
    assert 'active=4 slots=2 excessRejected=1 reused=1' in text and 'fourRadios uninterrupted' in text
    assert 'acks=1' in text and 'released=true safe=true' in text
    assert text.count('departed=true pending=false')>=2
    return dict(passed=cases[1:], clientAndBridgeRecoveryMs=values(text,r'recovered ms=(\d+)'),
                survivorsMs=one(text,r'survivors ms=(\d+)'),
                revokeAndWithdrawMs=values(text,r'policy observed ms=(\d+)'),
                withheld=values(text,r'stopAll withheld=(\d+) same=true'),
                excessMs=one(text,r'excessMs=(\d+)'),slotReuseMs=one(text,r'slotReuseMs=(\d+) newDial=true'),
                maxPhaseMs=max(values(text,r'directed=[26] ms=(\d+)')))


def measure(name, raw):
    reference = name=='baseline'
    spec, net, params = settings('candidate' if reference else name)
    text = raw.decode()
    header = dict(x.split('=',1) for x in text.splitlines()[0].split())
    assert header['clean']=='1' and int(header['net'])==net
    assert text.splitlines()[1].startswith('seed='+OLD+' FIELD_SQL=1 ')
    assert 'PASS seed49 012 11' in text and 'cleanEnd=1' in text
    source = header['source']
    expected = BASE if reference else SOURCE
    assert git('rev-parse',source+'^{tree}') == git('rev-parse',expected+'^{tree}')
    if not reference:
        assert git('rev-parse',source+':ConvoyMeshApp') == APP
    assert git('rev-parse',header['bench']+'^{tree}')==spec['expectedTree']
    out = dict(summarySha256=sha256(raw).hexdigest(), appTree=git('rev-parse',source+':ConvoyMeshApp'),
               benchTree=spec['expectedTree'],gateExit=one(text,r'gateExit=(\d+)'))
    if name=='controls':
        assert out['gateExit']==0
        return out | controls(text)
    target = int(params['B6_BACK_MS'])
    block = text.split('beforeLoss uninterrupted')[-1].split('teardown')[0]
    block = block[block.index('successor='):]
    start = fields(next(x for x in block.splitlines() if 'successor=' in x))
    assert int(start['targetMs'])==target and start['lag']=='7000'
    stamp = fields(next(x for x in block.splitlines() if 'backMs=' in x))
    assert stamp['sas']==stamp['restarted']==stamp['invalid']=='false'
    if name!='full':
        out.update(observe(raw,params))
    else:
        assert out['gateExit']==0 and 'PASS b6Back 012 11' in text
        assert values(block,r'initialSlots=(\d+) atDial=')==[2,1]
        assert stamp['counts']=='222' and stamp['kept']==stamp['fresh']=='true'
        assert stamp['dials']==stamp['delivered']=='2' and int(stamp['backMs'])<=45000
        assert block.count('steady uninterrupted')==5 and block.count('bothFresh=true')==3
        moves=values(block,r'again\d+ directed=6 ms=(\d+)')
        first=one(block,r'matrixBack directed=6 ms=(\d+)')
        steady=one(block,r'steadyMs=(\d+)')
        assert max([first]+moves)<=12000 and steady>=35000 and block.count('visible=6')==1+len(moves)
        out.update(stage='COMPLETE',returnMs=one(block,r'returnMs=(\d+)'),observedMs=stamp['backMs'],
                   peers='222',slotsAtDial=[2,1],matrixMs=first,moves=len(moves),maxMoveMs=max(moves),
                   steadyMs=steady,markerChecks=1+len(moves))
    events = [dict(elapsedMs=t,event='stop' if k=='release' else k)
              for t,k in re.findall(r'lossMs=(\d+) (scan|offer|release)=',block)]
    out['isolatedRadio'] = dict(zip(('scanMs','offerMs','otherMs','scans','offers'),exposure(events,target)))
    out.update(sas=False, restarted=False, invalid=False, kept=stamp['kept']=='true', fresh=stamp['fresh']=='true',
               maxAgeMs=values(block,r'bothFresh=true maxAgeMs=(\d+)'))
    if out['gateExit']==0:
        assert len(out['maxAgeMs'])>=3 and max(out['maxAgeMs']) < 16000
        out['maxAgeMs'] = out['maxAgeMs'][-3:]  # the three steady guards
    else:
        out['maxAgeMs'] = []  # no steady phase
    if name in ('baseline','candidate'):
        drop = one(block,r't=(\d+) A drop members=3 peers=1 sockets=1')
        out['pairClosuresAfterDropMs'] = [t-drop for t in values(block,r't=(\d+) [ABC] closeLink ') if t>drop]
    if name in ('long','relay'):
        counts=fields(next(x for x in block.splitlines() if 'pairStarts=' in x))
        elapsed=values(block,r'pairMove\d+ directed=2 ms=(\d+)')
        assert all(counts[k]=='0' for k in ('pairStarts','stops','closes','attempts','opensBeforeReturn'))
        assert len(elapsed)==int(counts['pairChecks']) and max(elapsed)<=12000
        out.update(pair=counts, pairPhaseMaxMs=max(elapsed),
                   pairChangeMs=values(block,r'lossMs=(\d+) pairChange='))
        assert len(out['pairChangeMs'])==len(elapsed)
        if name=='relay':
            out['bridgeMs']=one(block,r'newBridgeMs=(\d+)')
    return out


if __name__=='__main__':
    if not __debug__:
        raise SystemExit('Enable assertions')
    _, name, directory = sys.argv
    raw=(Path(directory)/'summary.txt').read_bytes()
    assert sha256(raw).hexdigest()==(Path(directory)/'summary.sha256').read_text().split()[0]
    print(json.dumps(measure(name,raw),indent=2))
