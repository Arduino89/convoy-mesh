"""Audit minimised B6 receipts, not radio performance. Run from repository root."""
import csv
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path
import re
import subprocess as sp
import sys

HERE = Path(__file__).resolve().parent
LAB = Path('experiments/wifi_direct_offline_lab/field50')
APP = 'ConvoyMeshApp'
FIXED = '70038abd4cf1da7b899f02537418e6ef52e3128d'
TIP = 'a1e26a8611b1579b8d41668cde0b82f469b9020c'
PROOFS = 'e4c82c3ce248129048c981d7b9d45a0b0a1e9aaf'
TARGET = '6476439a41aabfa462b1e40a839a6fc1c5ef07d5'
CAND = 'cdca43f3a6fde27d1ab3340d84fc54d1eb3ffc4f'
FINAL = '7a98dc9b75444fb847a4536d395457de7b3f48d1'
PIN = 'ba20d7c8c70d4fc46919e980c3b3a1036da1e29b'
BENCH = '24aa9d1c94c3054aae1ae37830193b5b2af07ebd'
START = '31987b93c8bc5a10548d0efdc91bfc4d9b4eb373'
B5 = '76ecaf5cc7ed58c3612811914e38c251345975d8'


def rows(name):
    with (HERE/(name+'.csv')).open() as f:
        for x in csv.DictReader(f):
            assert None not in x and None not in x.values()
            yield x


def index(name, key='id'):
    records = list(rows(name))
    items = {x[key]: x for x in records}
    assert len(items) == len(records)
    return items


def grouped(name):
    buckets = defaultdict(list)
    for x in rows(name):
        buckets[x['id']].append(x)
    return buckets


def git(*args):
    return sp.check_output(['git', *args], text=True).strip()


def code():
    assert not git('rev-parse', '--show-prefix')
    assert git('rev-parse', FINAL+'^') == PIN
    base = APP+'/android/app/src/'
    native = '/kotlin/com/example/convoy_mesh/'
    assert set(git('diff','--name-only',PIN,FINAL).splitlines()) == {
        APP+'/lib/ledger/shared_outing_controller.dart',
        APP+'/test/shared_outing_controller_test.dart',
        base+'main'+native+'SharedOutingRoom.kt',
        base+'main'+native+'SharedOutingBridge.kt',
        base+'test'+native+'SharedOutingIntegrationTest.kt'}
    assert git('rev-parse', FIXED+'^') == TIP
    assert set(git('diff','--name-only',TIP,FIXED).splitlines()) == {
        APP+'/lib/ledger/shared_outing_controller.dart',
        APP+'/test/shared_outing_controller_test.dart'}
    assert git('rev-parse', TIP+'^') == PROOFS
    assert git('rev-parse', PROOFS+'^') == TARGET
    assert git('rev-parse', PROOFS+':'+APP)==git('rev-parse', TARGET+':'+APP)
    assert set(git('diff','--name-only',PROOFS,TIP).splitlines()) == {
        APP+'/lib/ledger/shared_outing_controller.dart',
        APP+'/test/shared_outing_controller_test.dart'}
    assert git('rev-parse', TARGET+'^') == CAND
    assert set(git('diff','--name-only',CAND,TARGET).splitlines()) == {
        APP+'/lib/ledger/shared_outing_controller.dart',
        APP+'/test/shared_outing_controller_test.dart'}
    assert git('rev-parse', CAND+'^') == FINAL
    assert set(git('diff','--name-only',FINAL,CAND).splitlines()) == {
        APP+'/lib/ledger/shared_outing_controller.dart',
        APP+'/test/shared_outing_controller_test.dart',
        base+'main'+native+'SharedOutingRoom.kt',
        base+'test'+native+'SharedOutingIntegrationTest.kt'}
    assert git('rev-parse', PIN+'^') == BENCH
    assert git('rev-parse', BENCH+'^') == START
    assert len({git('rev-parse', ref+':'+APP) for ref in (B5,START,BENCH)}) == 1
    assert set(git('diff','--name-only',BENCH,PIN).splitlines()) == {
        APP+'/lib/ledger/shared_outing_controller.dart',
        APP+'/test/shared_outing_controller_test.dart'}
    assert all(Path(path).parent == LAB for path in
               git('diff','--name-only',START,BENCH).splitlines())
    trees = index('trees', 'variant')
    for key, ref in [('B5',B5), ('Bank',BENCH), ('B6a',PIN), ('B6b',FINAL), ('B6c',CAND), ('B6d',TARGET), ('B6e',TIP), ('B6',FIXED)]:
        assert trees[key]['parent'] == ref
        assert trees[key]['appTree'] == git('rev-parse', ref+':'+APP)
    assert trees['labX']['appTree']==trees['B6e']['appTree']
    assert trees['labAB']['appTree']==trees['B6']['appTree']
    assert trees['labAC']['parent']==FIXED and trees['labAC']['orderedPatches']=='labAC.patch'
    bank4=trees['FourFinal']['parent']
    assert git('rev-parse', bank4+':'+APP)==trees['B6']['appTree']
    assert set(git('diff','--name-only',BENCH,bank4,'--',str(LAB)).splitlines())=={
        str(LAB/name) for name in ('bank.dart','field_test.dart','README.md')}
    assert trees['FourNoAck']['parent']==bank4
    assert trees['FourNoAck']['orderedPatches']=='FourMissing.patch'
    return trees


def reproducible():
    for name in ('cost','sweep','envelope','pairs','trios','pause','compare','silence','skews','extras','align','omission','cycles','outcomes','before',
                 'reserve','shifts','roles','offers','contrast','narrow','horizon','energy','release','replicas','neutral','slow_offers'):
        result = sp.check_output([sys.executable,'-B',HERE/(name+'.py')])
        assert result == (HERE/(name+'.csv')).read_bytes(), name
    misses = {}
    for version in ('B5','Y','B6a','B6b','B6c','B6d','B6e','B6'):
        values = [r for r in rows('sweep') if r['version'] == version]
        assert len(values) == 32
        assert len({(x['role'],x['seed']) for x in values}) == 32
        selected = [x for x in values if x['seed'] in ('1','3')]
        assert len(selected) == 4
        misses[version] = sum(int(x['d6001']) for x in selected)
    assert misses == {'B5':595, 'Y':53, 'B6a':0, 'B6b':0, 'B6c':0, 'B6d':0, 'B6e':0, 'B6':0}
    assert all(not int(x['d7000_plus5']) for x in rows('sweep') if x['version']=='B6')
    exact = {(int(x['lag_ms']),int(x['reserve_ms']),int(x['need'])): int(x['missed_ms'])
             for x in rows('envelope') if x['version']=='B6'}
    assert exact[7000,5000,1] == exact[9000,2000,1] == 0
    assert exact[10000,1000,1] == 0 and exact[7000,0,2] > 0
    assert len(list(rows('pairs'))) == 405
    skews = [r for r in rows('skews') if r['lagMs']=='2000' and r['reserveMs']=='500']
    assert [int(r['missed']) for r in skews if r['version']=='B6']==[0]*6
    assert sum(int(r['missed']) for r in skews if r['version']=='labV')==64160
    assert all(r['miss7plus5']=='0' for r in rows('extras')
               if r['trace'] in ('GAP','TAIL','DARK','LATE','GAP2','TAIL2','DARK2','LATE2','GAP3','TAIL3','DARK3','LATE3','GAP4','TAIL4','DARK4','LATE4'))
    assert exact[12250,0,1]==174016
    assert any(r['version']=='B6e' and r['lag_ms']=='12250' and r['missed_ms']=='188016'
               for r in rows('envelope'))
    assert any(r['version']=='B6d' and r['lag_ms']=='12250' and r['missed_ms']=='314060'
               for r in rows('envelope'))
    assert any(r['version']=='B6c' and r['lag_ms']=='12000' and r['missed_ms']=='3878076'
               for r in rows('envelope'))
    print('Models and comparison reproduced, 4-calendar misses at 6001 ms',misses)


def launch(name, row, trees):
    assert re.fullmatch('[a-zA-Z0-9]+', name)
    assert 10 <= int(row['net']) <= 254
    assert row['app'] in trees and row['bank'] in trees
    assert row['exit'] in ('0','1') and re.fullmatch('[0-9a-f]{64}',row['sha256'])
    return dict(word.split('=', 1) for word in row['parameters'].split())


def phase(r):
    assert 0 <= int(r['matrixMs']) <= 12000
    assert 0 <= int(r['maxMoveMs']) <= 12000
    assert int(r['moves']) > 0 and int(r['markerChecks']) == int(r['moves'])+1
    assert int(r['steadyMs']) >= 35000 and r['sas'] == 'false'


def timeline(r, events):
    active = ready = False
    # The bench delays each positive list by the same amount. Compare
    # the originating scan with the one open on delivery, independently
    # of the app's recorded decision about that list.
    queued = []
    last = -1
    summary = {}
    counts = Counter()
    for e in events:
        t, k, v, d = int(e['elapsedMs']), e['event'], e['value'], e['detail']
        assert t >= last
        last = t
        counts[k] += 1
        if k == 'stop':
            assert int(v) == counts[k] and int(d) == counts['scan']
            active = ready = False
        elif k in ('scan','offer'):
            assert int(d) == counts['stop'] == counts['scan']+counts['offer']
            assert int(v) == counts[k]
            active = k == 'scan'
            ready = False
        elif k == 'return':
            assert v == '1' and t == int(r['returnMs']) and d == r['twoOwners']
        elif k == 'omitted':
            assert r['bank'] in ('Dropout','SlowDropout') and active and not ready and counts['return']==1
            assert v==r['skip']=='1' and int(d)==counts['scan']
        elif k == 'list':
            assert active and counts['return'] == 1 and int(v) == counts[k]
            queued.append(counts['scan'])
        elif k in ('late','current'):
            assert int(v) == counts['late'] + counts['current'] <= counts['list']
            assert int(d) >= int(r['lagMs'])
            origin = queued.pop(0)
            assert (k=='current') == (active and origin==counts['scan'])
            if k == 'current':
                assert active
                ready = True
        elif k == 'dial':
            assert active and ready and d == 'true' and counts['return'] == 1
            if int(v)==1:
                assert t-int(r['returnMs']) == int(r['dialFromReturnMs'])
        else:
            assert k == 'observed' and v == r['peers'] and d == r['observedMs']
    assert counts['return'] == counts['observed'] == 1
    assert not queued or r['result']=='BLOCK'
    for op, col in [('dial','dials'),('stop','stops'),('scan','scans'),
                    ('offer','offers'),('list','lists'),('late','late')]:
        assert counts[op] == int(r[col])
    if r['bank'] in ('Dropout','SlowDropout'):
        assert counts['omitted']==int(r['skip'])
    return counts


def returns(launches, parameters):
    data = index('return')
    guards = index('integrity')
    flow = grouped('flow')
    events = grouped('timeline')
    missing = index('incomplete')
    assert set(guards) == set(events) == set(flow) == set(data) | set(missing)
    assert not set(data) & set(missing)
    assert 'nStale' in missing
    for name,r in missing.items():
        assert launches[name]['exit']=='1' and r['result']=='BLOCK'
        assert (r['app'],r['bank']) == (launches[name]['app'],launches[name]['bank'])
        assert r['measuredReturn']==r['dials']=='0'
        assert all(e['event'] not in ('return','dial','observed') for e in events[name])
    print('No measurement:', sorted(missing))
    for tag, r in data.items():
        name = tag.split('_')[0]
        run = launches[name]
        assert (r['app'],r['bank']) == (run['app'],run['bank'])
        assert run['cases'].startswith('b6Back:') and run['rxMs']=='60'
        assert (run['exit']=='0') == (r['result']=='PASS')
        env = parameters[name]
        for col, key in zip(('role','seed','backTargetMs','afterScan','lagMs','skip'),
                            ('ROLE','SEED','BACK_MS','AFTER_SCAN','LAG_MS','MISS')):
            assert r[col] == env['B6_'+key]
        assert int(r['returnMs']) >= int(r['backTargetMs'])
        ticks = timeline(r, events[tag])
        state = guards[tag]
        assert state['markerChecks'] == r['markerChecks']
        assert r['sas'] == r['restarted'] == r['invalid'] == 'false'
        assert r['nativeBefore']=='0' or tag.startswith('lease') or r['bank'] in ('Ghost','Full')
        zero = [x['actor'] for x in flow[tag] if x['operation']=='closeLink']
        assert zero
        if r['stage'] != 'PAIR_LOSS':
            assert r['kept']=='true'
            if r['bank']=='Former':
                assert sorted(zero)==list('ABC')
            else:
                assert len(zero)==1, tag
        if r['peers']=='222':
            assert {x['actor'] for x in flow[tag] if x['peers']=='2'} == set('ABC')
        if r['result']=='PASS':
            assert r['stage']=='COMPLETE'
            assert r['peers']=='222' and int(r['observedMs'])<=45000
            assert int(r['dialFromReturnMs']) <= int(r['observedMs'])
            assert int(r['dials'])==(2 if r['bank']=='Full' else 1) and ticks['current']>=int(r['dials'])
            assert ticks['current']+ticks['late']==int(r['lists'])==int(r['received'])
            assert int(r['acks'])==int(r['stops'])==int(r['scans'])+int(r['offers'])
            assert r['fresh']=='true' and int(r['maxAgeMs']) < 16000
            assert state['steadyGuards']=='5' and state['freshPass']=='3'
            assert state['freshFail']==state['pairReleased']=='0'
            phase(r)
        else:
            assert r['result']=='BLOCK'
            if r['stage']=='PAIR_LOSS':
                assert r['kept']=='false' or state['pairReleased']=='1'
            elif r['stage']=='FRESH_GAP':
                assert state['freshFail']!='0'
            elif r['stage']=='POST_AUTH':
                assert r['peers']=='222'
            else:
                assert int(r['observedMs'])>=45000 and r['peers']!='222'
                if r['stage'] in ('PEERS_PARTIAL','DIAL_ONLY','FULL_NO_RETRY'):
                    assert int(r['dials']) and ticks['current']
                    if r['stage']=='PEERS_PARTIAL':
                        assert '2' in r['peers']
                    else:
                        assert r['peers']=='110'
                elif r['stage']=='NO_LIST':
                    assert not ticks['list'] and not ticks['dial']
                else:
                    assert r['stage']=='STALE_OR_PENDING' and ticks['list']
                    assert not ticks['current'] and not ticks['dial']
    return data


def critical(data):
    comparisons = index('compare','case')
    assert len(comparisons) == 19
    for v in ('B5','Y','B6a','B6b','B6c','B6d','B6e','B6'):
        print(v,dict(Counter(x[v+'Stage'] for x in comparisons.values())))
    assert all(data[tag]['stage']=='NO_LIST' for tag in ('bEarly','bEnd','bGap','bMirror'))
    assert data['yDelay']['stage']=='PEERS_PARTIAL'
    for k,lag in [('Six',6001),('Seven',7000)]:
        row = comparisons[k]
        assert row['role']=='successor' and row['seed']=='3'
        assert row['targetMs']=='10000' and int(row['lagMs'])==lag
        b,y,n,f,z,t,u,m = (data[row[v+'Id']] for v in ('B5','Y','B6a','B6b','B6c','B6d','B6e','B6'))
        assert b['lists']=='0' and b['dials']=='0'
        assert int(y['firstLateMs'])>=lag and y['dials']=='0'
        for candidate in (n,f,z,t,u,m):
            assert int(candidate['firstCurrentMs'])>=lag and candidate['result']=='PASS'
    assert data['nOffer']['twoOwners']=='true' and data['nListen']['twoOwners']=='false'
    chain=grouped('timeline')['m6Handoff']
    after=chain[next(i for i,e in enumerate(chain) if e['event']=='return'):]
    assert [e['event'] for e in after]==[
        'return','list','stop','scan','list','late','current','dial','observed']
    assert after[5]['value']=='1' and after[6]['value']=='2'
    assert int(after[5]['elapsedMs'])<int(after[6]['elapsedMs'])<=int(after[7]['elapsedMs'])
    assert int(data['nBefore']['late']) and not int(data['nAfter']['late'])
    assert data['nEnd']['stage']=='FRESH_GAP'
    for tag in ('nEndObs','nEndClean','nStaleClean','nOther','nWorst','nStart','nSlow'):
        assert data[tag]['result']=='PASS', tag
    assert {x['B6aId'] for x in comparisons.values() if x['B6aStage']!='COMPLETE'} == {'nEnd'}
    assert all(data[tag]['stage']=='PAIR_LOSS' for tag in ('leaseB','leaseY','leaseN','leaseM'))
    assert data['nCombined']['stage']=='STALE_OR_PENDING'
    for k in ('nStaleClean','fStale','fBefore','zStale','zBefore','tStale','tBefore','uStale','uBefore','m6Stale','m6Before','m6EdgeLate'):
        assert int(data[k]['late']) and data[k]['dials']=='1', k
    for tag in ('m6SixReplay','tCombined','m6Combined','m6Pulse','m6Other','m6Worst','m6Start','m6Slow',
                'm6Twice_1','m6Twice_2','m6Former','m6EdgeFit','m6EdgeLate','m6Exit','m6Enter',
                'm6BeforeMid','m6AfterMid'):
        assert data[tag]['stage']=='COMPLETE',tag
    assert data['m6Exit']['twoOwners']=='true' and data['m6Enter']['twoOwners']=='false'
    assert data['m6EdgeFit']['late']=='0'
    assert data['bFormer']['stage']=='NO_LIST'
    assert data['zOver']['stage']=='STALE_OR_PENDING'
    for k in ('bOver','yOver','proofOver','m6Over','zOver'):
        r = data[k]
        assert [r[j] for j in ('seed','role','lagMs','backTargetMs')] == [
            '1','scanner','12250','44500']
        if k!='zOver':
            assert r['stage']=='COMPLETE',k
    assert {x['B6cId'] for x in comparisons.values() if x['B6cStage']!='COMPLETE'} == {'zLong'}
    assert {x['B6dId'] for x in comparisons.values() if x['B6dStage']!='COMPLETE'} == {'tMiss'}
    assert all(x['B6Stage']=='COMPLETE' for x in comparisons.values())
    for x in comparisons.values():
        for variant in ('B6a','B6b','B6c','B6d','B6e','B6'):
            row = data[x[variant+'Id']]
            assert row['peers']=='222' and int(row['observedMs'])<=45000
            assert row['kept']==row['fresh']=='true'
            assert 0<=int(row['matrixMs'])<=12000
    assert data['zLong']['stage']=='FRESH_GAP'
    assert data['tMiss']['stage']=='POST_AUTH'
    failed = index('failures')
    for k,r in failed.items():
        assert data[k]['result']=='BLOCK' and data[k]['peers']=='222'
        if r['phase'].startswith('again'):
            assert int(r['phase'][5:])==int(data[k]['moves'])+1
    assert failed['tMiss']['phase']=='again6'
    assert set(failed['tMiss']['fault'].split())=={'BC=sample','CB=sample'}
    assert failed['tMiss']['rxDelta']=='52/26/26'
    assert failed['tMiss']['peersOnExit']=='222'
    assert failed['tMiss']['rotations']=='0'
    assert failed['zLong']['maxGoodAgeMs']=='15865'
    former = index('former')
    assert set(former)=={x for x,r in data.items() if r['bank']=='Former'}
    for tag,rec in former.items():
        assert 0<int(rec['bridgeMs'])<=7100 and 0<int(rec['pairMs'])<=12000


def groups(launches):
    data = index('groups')
    switches = grouped('switches')
    for tag,r in data.items():
        run = launches[tag]
        assert (r['app'],r['bank']) == (run['app'],run['bank'])
        assert r['sas']=='false'
        limit = 7100 if r['bank'] in ('Stagger','Blackout','Eclipse','Dusk','Offset','Known') else 45000
        assert int(r['limitMs'])==limit
        if r['bank'] in ('Stagger','Joint','Silent','Split','Known','Dusk','Offset','Eclipse','Blackout'):
            assert tag in switches and int(r['stopAfterMs'])>0
        if r['result']=='PASS':
            assert run['exit']=='0' and int(r['observedMs']) <= limit
            assert (r['directions'], r['peers']) == (('6','222') if r['bank']=='Islands' else ('2','011'))
            phase(r)
        else:
            assert run['exit']=='1' and int(r['observedMs']) > limit
    print('Group outcomes',dict(Counter(r['result'] for r in data.values())))
    return data


def fourth_phone(launches,ctrl,data):
    # The original failure and its replay are never overwritten.
    r=data['m6B2']
    assert len(r)==9 and r[-1]['case']=='b2Four' and r[-1]['result']=='BLOCK'
    assert all(x['result']=='PASS' for x in r[:-1])
    assert len(data['m6B2R'])==len(data['rB2'])==10
    assert launches['m6B2']['bank']=='Bank'
    assert launches['m6B2R']['bank']=='FourFinal'
    assert all(launches['m6B2'][k]==launches['m6B2R'][k]
               for k in ('app','cases','net','leadMs','rxMs','parameters'))
    assert all(x['result']=='PASS' for x in data['m6B2R'])
    assert sum(int(x['stableIds']) for x in ctrl['m6B2'])==10
    for name in ('rB2','m6B2R'):
        assert sum(int(x['stableIds']) for x in ctrl[name])==12
    log=grouped('four_watch')
    assert set(log)=={'m6Watch','bWatch'}
    for name,rows_here in log.items():
        assert launches[name]['bank']=='FourWatch'
        ops=[x['stage'] for x in rows_here]
        assert ops[:-1]==['return','connectPeer','open','closeLink','stopAll']
        assert all(x['connected']==x['sas']=='false' and x['visible']==x['peers']=='0'
                   and x['slots']=='2' for x in rows_here)
        end=rows_here[-1]
        assert end['released']=='true' and end['dial']=='1'
        assert data[name][0]['case']=='b2Four'
        if name=='m6Watch':
            assert end['stage']=='timeout' and end['draws']=='0' and int(end['ms'])>=12000
            assert data[name][0]['result']=='BLOCK'
        else:
            assert end['stage']=='passed' and end['draws']=='1' and int(end['ms'])<12000
            assert data[name][0]['result']=='PASS'
    proof=index('four_gate')
    assert set(proof)=={'bFourGate','m6FourGate','bFourMissing','m6B2R','bFourFinal','bNoAckFinal'}
    for name,row in proof.items():
        bank=launches[name]['bank']
        observed,=[x for x in data[name] if x['case']=='b2Four']
        base,=[x for x in ctrl[name] if x['case']=='b2Four']
        assert row['result']==observed['result']
        expected='connectPeer,open,opened,closeLink,stopAll'
        if bank in ('FourFinal','FourNoAck'):
            expected=expected.replace('closeLink','closeLink,closed')
        if bank in ('FourMissing','FourNoAck'):
            assert row['result']=='BLOCK' and row['acks']=='0'
            assert int(row['draws'])>0 and int(row['excessMs'])>=12000
            assert row['events'].startswith(expected) and not row['reuseMs']
            continue
        assert row['result']=='PASS' and row['released']==row['safe']=='true'
        assert row['events']==expected and row['acks']=='1'
        assert int(row['excessMs'])<=12000 and int(row['reuseMs'])<=45000
        assert int(row['fullMs'])<=12000 and int(row['newSixMs'])<=12000
        assert base['fourFullMs']==row['fullMs'] and base['fourAndRetry']=='1'
        assert row['draws']==('0' if name.startswith('m6') else '1')
    print('Four-controller checks include the original failed wait and absent-ack controls.')


def regressions(launches):
    data = grouped('regression')
    ctrl = grouped('controls')
    assert set(ctrl)==set(data)
    for name,batch in data.items():
        run = launches[name]
        specs = run['cases'].split()
        assert len(batch)==len(ctrl[name])
        for r, c, spec in zip(batch, ctrl[name], specs[:len(batch)], strict=True):
            parts = spec.split(':')
            case = parts[0]
            key = [case, *parts[1:], *['012','11'][len(parts)-1:]]
            for rec in r,c:
                assert [rec[k] for k in ('case','order','flags')]==key
            if r['result']=='BLOCK':
                assert run['exit']=='1' and r is batch[-1]
                continue
            if case in ('missing','stale'):
                assert r['result']=='REJECT' and r['flutterExit']=='1'
                assert c['rejection']==('sample' if case=='missing' else case)
                continue
            assert r['result']=='PASS' and r['flutterExit']=='0'
            if r['maxPhaseMs']:
                assert int(r['maxPhaseMs'])<=12000
            if r['maxPairAgeMs']:
                assert int(r['maxPairAgeMs'])<16000
            if case.startswith('b1') and r['outcomeVisible']:
                assert r['outcomeVisible']=='1' and r['falseFailure']=='false'
            if case in ('revoke','withdraw'):
                assert r['policy']=='first=2/1/0/0 second=2/1/0/0 departed=true pending=false'
            if case.startswith('b2'):
                assert c['unsafeCycles']=='0'
                assert c['privateCycles']==c['stableIds']
                if case=='b2Four':
                    assert c['fourAndRetry']=='1' and int(c['fourFullMs'])<=12000
                else:
                    assert int(c['pairRecoveryMs'])<=7100 and int(c['trioRecoveryMs'])<=45000
                if case=='b2Fence':
                    assert c['explicitOnly']=='1' and c['blocked']=='2'
            if case.startswith('b3') and c['maxNamedMs']:
                assert int(c['maxNamedMs'])<=12000
            if case.startswith('b4'):
                assert c['permissions']=='3' and c['live']=='0'
                if case in ('b4New','b4Lag'):
                    assert (c['clean'],c['resume'],c['sameGroup'])==('false','111','true')
                if case in ('b4NewClean','b4LagClean'):
                    assert (c['clean'],c['resume'],c['sameGroup'])==('true','000','false')
            if case.startswith('b5'):
                assert c['revoked']=='1' and int(c['unilateralDenied'])>=2
                if case in ('b5ReadLimit','b5ReadStall'):
                    assert r['visibleExpiry']=='1/1'
                    assert int(r['afterSasMs'])>0
                    if case=='b5ReadLimit':
                        assert int(r['afterInviteMs'])>=60000
                    else:
                        assert int(r['afterSasMs'])>=15000
                else:
                    assert int(r['firstSixMs'])<=12000 and int(r['maxChangeMs'])<=12000
                    assert int(r['changes'])>0 and int(r['markerChecks6'])>int(r['changes'])
                    assert int(r['stableMs'])>=(105000 if case=='b5Field' else 35000)
                    if case=='b5Field':
                        assert r['visibleExpiry']=='3/3'
        assert len(batch)<=len(specs)
        assert run['exit']=='1' or len(batch)==len(specs)
    early = ('rB1','rB2','rB3','rB4','rPolicy','rField','rNoDelay','rRead')
    for name in early:
        assert 'm6'+name[1:] in data
        a,b = (launches[v+name[1:]] for v in ('r','m6'))
        assert a['app']=='B6a' and b['app']=='B6'
        assert all(a[k]==b[k] for k in ('cases','bank','leadMs','rxMs'))
    failed = {(x['id'], x['case']) for batch in data.values() for x in batch if x['result']=='BLOCK'}
    assert failed=={(x['id'],x['case']) for x in rows('block')}
    assert ('rRead','b5ReadLimit') in failed
    for name in ('baseRead','rReadCheck'):
        assert len(data[name])==2 and all(r['result']=='PASS' for r in data[name])
    fourth_phone(launches,ctrl,data)
    return data


def complete():
    trees = code()
    launches = index('runs')
    assert len({r['sha256'] for r in launches.values()})==len(launches)
    params = {name:launch(name,r,trees) for name,r in launches.items()}
    reception = returns(launches,params)
    other = groups(launches)
    checks = regressions(launches)
    known = ({n.split('_')[0] for n in reception} | set(other) | set(checks) |
             set(index('incomplete')) | set(index('setup')))
    assert set(launches)==known
    print(len(launches),'batches,',len(reception),'measured returns,',len(other),'group scenarios')
    print('All returns',dict(Counter(x['stage'] for x in reception.values())))
    print('All regression results',dict(Counter(x['result'] for v in checks.values() for x in v)))
    return reception, other, checks


def repeated(data, groups):
    for k in ('EdgeLoss','Hard','Tardy'):
        prefixes = ('b','y','t','a','h','m6') if k!='Tardy' else ('b','y','u','paced','m6')
        rows_here = [data[p+k] for p in prefixes]
        for col in ('bank','role','seed','backTargetMs','afterScan','lagMs','skip'):
            assert len({x[col] for x in rows_here}) == 1
        assert rows_here[0]['bank']=='Dropout' and rows_here[0]['lagMs']=='7000'
        assert rows_here[0]['skip']=='1'
        assert all(rows_here[i]['stage']=='COMPLETE' for i in [0,1,-1]), k
    for k in ('EdgeLoss','Hard'):
        assert data['t'+k]['stage']=='NO_LIST'
    assert data['uTardy']['stage']=='STALE_OR_PENDING'
    assert data['aEdgeLoss']['stage']=='PEERS_PARTIAL'
    for k,closed in [('ReleaseS','5'),('ReleaseC','4')]:
        for prefix in ('ph','m6'):
            x = data[prefix+k]
            assert x['bank']=='Dropout' and x['stage']=='COMPLETE'
            assert x['afterScan']==closed and x['skip']=='1'
            assert x['lagMs']=='7000' and x['seed']=='99991'
    assert data['m6Limit']['stage']=='COMPLETE'
    trials=index('later')
    assert set(trials)=={k for k,r in groups.items() if r['bank']=='LaterPair'}
    for k,x in trials.items():
        assert x['successor'] in ('B','C')
        assert x['sSeed']=='10016' and x['cSeed']=='10029'
        r=groups[k]
        assert int(r['outsideMs'])>=206500
        assert r['result']==x['result'] and x['pairMs']==r['observedMs']
        assert int(x['returnAtMs'])>int(x['zeroMs'])
    assert trials['phLater']['calls']=='0' and trials['phLater']['result']=='BLOCK'
    assert trials['m6Later']['result']=='PASS'
    assert all(groups[k+'Drift']['result']=='PASS' for k in ('b','y','ph','m6'))
    assert all(groups[k+'Drift']['result']=='BLOCK' for k in ('u','paced'))
    assert all(groups[k+'Joint']['result']=='PASS' for k in ('ph','m6'))
    matrix=list(rows('discriminate'))
    assert len(matrix)==12
    for before, after in zip(matrix[::2],matrix[1::2],strict=True):
        assert before['selector']==after['selector']
        assert before['test']==after['test']==after['controller']
        assert int(before['fail'])>0 and not int(after['fail'])
        assert int(before['pass'])+int(before['fail'])==int(after['pass'])
        for x in (before,after):
            assert re.fullmatch('[a-f0-9]{64}',x['failedNamesSha256'])
    rows_h={(r['lo'],r['hi']):r for r in rows('horizon')}
    primary=rows_h['0','1']
    assert all(primary[k]=='0' for k in ('same0','omit7plus2','no7plus5','no9plus2'))
    assert primary['same2']=='3'
    assert rows_h['0','2']['same0']=='321'
    print('Independent jitter and omitted-list comparisons checked')


def side_cases(launches, params, data, groups):
    for name,r in index('setup').items():
        assert launches[name]['exit']=='1'
        assert (r['app'],r['bank'])==(launches[name]['app'],launches[name]['bank'])
        assert r['stage'] in ('seed49','initial','secondClose')
    full = index('ghost')
    assert set(full)=={k for k,r in data.items() if r['bank'] in ('Ghost','Full')}
    assert data['fGhost']['stage']=='PAIR_LOSS'
    assert all(data[k]['stage']=='FULL_NO_RETRY' for k in ('fFull','pFull'))
    events = grouped('timeline')
    for k,row in full.items():
        r = data[k]
        for col in ('app','returnMs','kept','fresh','observedMs','peers','result'):
            assert r[col]==row[col],(k,col)
        assert [x['elapsedMs'] for x in events[k] if x['event']=='dial']==row['dialAtMs'].split()
        if row['result']=='PASS':
            assert row['peersAtDial']=='2 1'
            last = [x['event'] for x in events[k]]
            a = last.index('dial')
            b = last.index('dial',a+1)
            assert last[a+1:b]==['stop','scan','list','current']
            assert int(events[k][a+2]['elapsedMs'])>=35000
    known = index('known')
    blackout = index('blackout')
    assert set(known)=={k for k,r in groups.items() if r['bank']=='Known'}
    assert set(blackout)=={k for k,r in groups.items()
                           if r['bank'] in ('Blackout','Eclipse','Dusk','Offset')}
    joint = index('joint')
    assert set(joint)=={k for k,r in groups.items() if r['bank']=='Joint'}
    for k,x in {**known, **blackout, **joint}.items():
        env = params[k]
        row = groups[k]
        assert row['result']==x['result'] and row['observedMs']==x['pairMs']
        delivered = list(map(int,x['lagMs'].split()))
        assert int(x['queued']) >= len(delivered)
        assert all(t>=int(env['B6_LAG_MS']) for t in delivered)
        if int(env['B6_LAG_MS']) and row['result']=='PASS':
            assert delivered
        if k in joint:
            assert int(row['outsideMs'])>=int(env['B6_BACK_MS'])
        elif k in known:
            assert int(x['fromSearchMs'])>=int(env['B6_BACK_MS'])
        else:
            assert x['holdBoth']==('true' if env['B6_BOTH']=='1' else 'false')
            assert x['requestedMs']==env['B6_BACK_MS']
            if row['bank']!='Blackout':
                assert all(int(x[col])>=0 for col in ('ageB','ageC'))
    assert known['winKnown']['result']=='BLOCK'
    assert known['bKnown']['result']==known['proofKnown']['result']=='PASS'
    assert data['nTrip']['stage']=='FRESH_GAP'
    probes = grouped('probes')
    assert any(x['event']=='rtt' and x['live']=='false' and x['tripMs']=='5610'
               for x in probes['nTrip'])
    assert any(x['event']=='gap' and x['native']=='false' for x in probes['nTrip'])
    for k in ('m6Full','m6FullMirror','m6Over','m6Former','m6SixReplay'):
        assert data[k]['app']=='B6' and data[k]['stage']=='COMPLETE',k
    for name in ('Apart Islands Split Flip Blind Occult Budget Quiet LateQuiet '
                 'Skew18 Skew24 Skew31 Peer24 Peer31 Gone Away Dark DarkOther DarkBoth '
                 'Mix BothLag DarkLag DarkOtherLag Door BothGate BothSkew Known').split():
        row = groups['m6'+name]
        assert row['app']=='B6' and row['result']=='PASS',name
    replica = launches['m6SixReplay']
    assert all(replica[k]==launches['m6Six'][k] for k in
               ('app','bank','cases','parameters','leadMs','rxMs'))
    print('Setup stops', sorted(index('setup')))
    print('Every measured re-entry dial follows a current list in its own session.')


def slow_returns(data):
    events=grouped('timeline')
    guard=index('integrity')
    launches=index('runs')
    observed = {}
    for stem,variants,at,skip in (
            ('SlowLate','b y m6',104500,0), ('SlowSkip','b y m6 ac',104500,1),
            ('SlowCross','m6 ac',90500,1),
            ('SlowSkipObs','m6',104500,1), ('SlowCrossObs','ac',90500,1)):
        for version in variants.split():
            k = version+stem
            rec = data[k]
            assert rec['role']=='scanner' and rec['seed']=='3'
            assert rec['lagMs']=='7000' and int(rec['skip'])==skip
            assert rec['bank']==('SlowDropout' if stem.endswith('Obs') else 'Slow')
            assert 'B6_ACK_MS=4500' in launches[k]['parameters'].split()
            assert rec['acks']==guard[k]['ackHolds']
            assert int(rec['backTargetMs'])==at and int(rec['returnMs'])>=at
            assert rec['kept']==rec['fresh']=='true'
            assert rec['sas']==rec['invalid']==rec['restarted']=='false'
            if rec['result']=='BLOCK':
                assert rec['stage']=='STALE_OR_PENDING' and rec['dials']==rec['received']=='0'
                queued,=[int(x['elapsedMs']) for x in events[k] if x['event']=='list']
                assert queued+7000>=int(rec['returnMs'])+45000
            else:
                assert rec['stage']=='COMPLETE'
            if stem.endswith('Obs'):
                assert rec['stage']==data[k[:-3]]['stage']
                assert [x['event'] for x in events[k] if x['event'] in
                        ('return','omitted','list','current','late')]==['return','omitted','list']
            observed[k]=rec['result']
    assert {k for k,val in observed.items() if val=='BLOCK'}=={
        'bSlowSkip','ySlowSkip','m6SlowSkip','acSlowCross','m6SlowSkipObs','acSlowCrossObs'}
    print('Confirmed both directions of the slow-release tradeoff.')


def joint_events(groups):
    joint = index('joint')
    times = grouped('switches')
    lists = grouped('pair_lists')
    assert set(lists)==set(joint)
    for name,batch in lists.items():
        rec = joint[name]
        assert [x['lagMs'] for x in batch]==rec['lagMs'].split()
        assert len(batch)==int(rec['queued'])
        start,end = int(batch[0]['returnAtMs']),int(batch[0]['observedAtMs'])
        assert abs(end-start-int(rec['pairMs']))<=5
        turns=[(int(x['elapsedMs']),x['phone'],x['operation']) for x in times[name]]
        actions=[(t,p) for t,p,a in turns if a=='connectPeer' and start<=t<=end]
        assert len(actions)==1
        for n,x in enumerate(batch):
            p=x['scanner']
            t,u=int(x['queuedAtMs']),int(x['deliveredAtMs'])
            assert start==int(x['returnAtMs'])<=t<u<=int(x['observedAtMs'])==end
            assert abs(u-t-int(x['lagMs']))<=5
            remote='C' if p=='B' else 'B'
            def mode(phone,at):
                return [(a,b) for a,c,b in turns if c==phone and a<=at and
                        b in ('discoverPeers','createOwnerGroup','stopAll')][-1]
            first=mode(p,t)
            assert first[1]=='discoverPeers'
            assert mode(remote,t)[1]=='createOwnerGroup'
            if mode(p,u)!=first:
                # The scanner had already closed this search before delivery.
                assert n+1<len(batch) and int(batch[n+1]['deliveredAtMs'])<=actions[0][0]
                assert mode(p,u)[1] in ('createOwnerGroup','stopAll')
                assert (name,n) in (('m6Eleven',0),('acEleven',0))
            else:
                assert n+1==len(batch)
                call,client=actions[0]
                assert p==client and u<=call and first==mode(p,call)
                still_offering=mode(remote,t)==mode(remote,call)
                assert still_offering==(groups[name]['result']=='PASS')
    assert groups['m6Eleven']['result']==groups['bEleven']['result']=='BLOCK'
    assert groups['yEleven']['result']==groups['acEleven']['result']=='PASS'
    assert all(groups[n+'Joint']['result']=='PASS' for n in ('b','m6','y'))


def isolated(launches, data):
    # All four timing failures remain in the initial results.
    for name in ('nEnd', 'nStale', 'zLong', 'tMiss'):
        new = name+'Clean'
        a, b = launches[name], launches[new]
        assert a['bank'] == b['bank'] == 'Bank'
        assert (a['exit'], b['exit']) == ('1','0')
        assert all(a[t]==b[t] for t in ('app','cases','parameters','leadMs','rxMs'))
        assert data[new]['stage']=='COMPLETE'
    matches = list(rows('replicas'))
    assert [int(r['order']) for r in matches] == list(range(1,31))
    assert {r['id'] for r in rows('runs') if r['id'].endswith('Replay')} == {
        r['replayId'] for r in matches}
    assert len({r['replayId'] for r in matches})==30
    assert len({r['case'] for r in matches})==10
    for case in {r['case'] for r in matches}:
        assert {r['app'] for r in matches if r['case']==case}=={'B5','Y','B6'}
    for r in matches:
        prev, new = r['firstId'], r['replayId']
        assert launches[new]['bank'] == launches[prev]['bank'] == 'Bank'
        assert int(launches[new]['net']) == 224 + int(r['order'])
        assert data[new]['stage']==r['replayStage'] and data[prev]['stage']==r['firstStage']
        assert data[new]['app']==data[prev]['app']==r['app']
    for version in ('B5','Y','B6'):
        block = [r for r in matches if r['app']==version]
        print(version, 'sequential replay', dict(Counter(r['replayStage'] for r in block)),
              'changed stage', [r['case'] for r in block if r['firstStage']!=r['replayStage']])


def pressure(launches, params, data):
    phases = grouped('delays')
    failures = index('failures')
    assert set(phases)=={k for k,r in launches.items() if r['bank']=='PressureSeed'}
    assert {'bLoadBase','m6LoadBase','bLoad','m6Load','tMissTrace','tLoad'} <= set(phases)
    assert failures['tMiss']['phase']=='again6'
    assert set(failures['tMiss']['fault'].split())=={'BC=sample','CB=sample'}
    for name, batch in phases.items():
        r = data[name]
        assert r['peers']=='222' and int(r['observedMs'])<=45000
        assert int(r['matrixMs'])<=12000 and r['role']=='scanner'
        assert r['seed']=='3' and r['backTargetMs']=='10000' and r['lagMs']=='0'
        assert [int(v['move']) for v in batch]==list(range(1,len(batch)+1))
        assert {v['receiveMs'] for v in batch}=={params[name]['B6_PRESSURE_MS']}
        done = [int(v['phaseMs']) for v in batch if v['phaseMs']]
        assert len(done)==int(r['moves']) and max(done,default='')==(
            int(r['maxMoveMs']) if r['maxMoveMs'] else '')
        assert all(0<=ms<=12000 for ms in done)
        if r['stage']=='POST_AUTH':
            assert not batch[-1]['phaseMs'] and len(done)+1==len(batch)
            assert failures[name]['phase']=='again'+str(len(batch))
        else:
            assert r['stage'] in ('COMPLETE','FRESH_GAP') and len(done)==len(batch)
        for v in batch:
            for n,m in [('accepted','peakMs'),('invalid','peakInvalidMs')]:
                assert int(v[n])>=0 and bool(int(v[n]))==bool(v[m])
            assert int(v['superseded'])>=0 and int(v['postResult'])>=0
            assert not v['peakMs'] or 0<=int(v['peakMs'])<=5000
            assert not v['peakInvalidMs'] or int(v['peakInvalidMs'])>=0
    for base,new in [('bLoadBase','m6LoadBase'),('bLoad','m6Load'),('bLoad','tLoad'),
                     ('tMissLoad','m6MissLoad'),('tMissHeavy','m6MissHeavy')]:
        assert params[base]==params[new]
    assert all(data[k]['stage']=='COMPLETE' for k in ('bLoadBase','m6LoadBase','tMissTrace'))
    for n in ('bLoad','m6Load','tLoad'):
        assert failures[n]['fault']=='BC=sample'
    for n in ('tMissLoad','m6MissLoad'):
        assert failures[n]['fault']=='CB=sample'
    for n in ('tMissHeavy','m6MissHeavy'):
        assert set(failures[n]['fault'].split())=={'BC=sample','CB=sample'}
    assert phases['m6MissHeavy'][0]['postResult']=='1'
    assert phases['tLoad'][0]['peakInvalidMs']=='5175'
    for n in phases:
        delay=params[n]['B6_PRESSURE_MS']
        if delay!='60':
            assert failures[n]['phase']=='again1' and failures[n]['peersOnExit']=='222'
            assert data[n]['stage']=='POST_AUTH'
            assert int(phases[n][0]['superseded'])>0
    print('Post-authentication delay tests', len(phases), 'batches,',
          sum(map(len,phases.values())), 'attempted phases')


def local_checks():
    trees=index('trees','variant')
    results={}
    for x in rows('checks'):
        k=(x['app'],x['group'])
        assert k not in results and x['appTree']==trees[k[0]]['appTree']
        results[k]=x
    def tests(app,group,n,f=0):
        r=results[app,group]
        assert int(r['passed'])==n and int(r['failed'])==f
    broad=[results[k,'lib_test']['detail'] for k in ('B5','B6a','B6')]
    assert len(set(broad))==1 and re.fullmatch(
        r'exit=2 warnings=5 info=14 machineNormalizedSha256=[0-9a-f]{64}',broad[0])
    assert results['B6','changed_files']['detail']=='exit=0'
    tests('B6','controller',144)
    tests('B6','jitter16',77*16)
    tests('B6a','suite',510,1)
    tests('B6a','isolated_background_lab',1)
    tests('B6','isolated_suite',568)
    for key in (('B6a','suite'),('B6','isolated_suite')):
        assert 'mockTiles400=321' in results[key]['detail']
    tests('B6','original',50)
    calendars=[k for k,g in results if g=='calendar']
    assert len(calendars)==20 and 'B6' in calendars
    for v in calendars:
        tests(v,'calendar',160)
    samples=list(rows('boundary'))
    assert len(samples)==15
    for v,n in [('B5',48),('B6b',49),('B6',52)]:
        tests(v,'instrumented',n)
        for reply,delay,keep in [('current',4999,True),('current',5000,True),
                                 ('current',5001,False),('current',5610,False),
                                 ('superseded',5610,True)]:
            x,=[r for r in samples if r['app']==v and r['reply']==reply
                and int(r['tripMs'])==delay]
            assert x['visibleOrRetained']==str(keep).lower() and x['resumedOrUpdated']=='true'
    model=index('release','floorMs')
    assert all(r['points']=='8160032' and r['no7plus5']=='0' for r in model.values())
    assert model['0']['omit7plus5']=='414272'
    assert model['4500']['omit7']=='854240'
    offers=index('energy','offerC')
    assert offers['12']['all0']=='6579' and offers['10']['all0']=='26959'
    assert offers['12']['active_s']=='255.1875' and offers['12']['starts']=='19.0'
    options=list(rows('neutral'))
    assert len(options)==360
    assert [options[0][k] for k in ('all0','all2','all7')]==[offers['12'][k] for k in ('all0','all2','all7')]
    assert sum(r['d11']=='0' for r in options)==31
    assert not any(r['d11']==r['d13']=='0' for r in options)
    slow={(r['ackMs'],r['offerMs']):r for r in rows('slow_offers')}
    assert len(slow)==12 and all(row['no7plus5']=='0' for row in slow.values())
    small,large=[slow['4500',k] for k in ('12000','15000')]
    assert int(small['skip7'])==423120 and int(large['skip7'])==760128
    assert int(large['worseThan12'])-int(large['betterThan12'])==760128-423120
    assert int(small['lagFrom90500'])<45000<int(large['lagFrom90500'])
    assert int(large['lagFrom104500'])<45000<int(small['lagFrom104500'])
    print('Host checks and freshness boundaries consistent')


if __name__ == '__main__':
    if not __debug__:
        raise SystemExit('Python assertions must be active')
    reproducible()
    data, groups_observed, controls = complete()
    critical(data)
    local_checks()
    runs = index('runs')
    args = {k:dict(word.split('=',1) for word in r['parameters'].split()) for k,r in runs.items()}
    isolated(runs, data)
    pressure(runs, args, data)
    repeated(data, groups_observed)
    joint_events(groups_observed)
    slow_returns(data)
    side_cases(runs, args, data, groups_observed)
    for title, items in [('return',data),('group',groups_observed)]:
        print(title,'B6',dict(Counter(r['result'] for r in items.values() if r['app']=='B6')))
        print(title,'B6 adverse results',sorted(k for k,r in items.items()
            if r['app']=='B6' and r['result']=='BLOCK'))
    print('Regression B6',dict(Counter(r['result'] for k,batch in controls.items()
                                       for r in batch if runs[k]['app']=='B6')))
    print('Receipts consistent. RF_UNVERIFIED. Independent review required.')
