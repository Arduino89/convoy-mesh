"""Regenerate each DUTY and RELAY trace using the indicated source tree."""
from contextlib import ExitStack
from pathlib import Path
import os
import subprocess as sp
from tempfile import TemporaryDirectory
from replay import HERE, checkout, git, records


def measure(key, v):
    with TemporaryDirectory() as tmp, ExitStack() as stack:
        root = Path(tmp)/'controller'
        checkout(root, v['parent'], stack, v)
        result = sp.check_output(
            ['bash', HERE/'calendar.sh', root], text=True)
        assert 'appTree='+v['appTree'] in result
        assert '+160: All tests passed!' in result, key
        out = {}
        for label, n in [('DUTY',32),('RELAY',16),('DARK',32),('LATE',16),('AGED',32),('GAP',32)]:
            rows = [s for s in result.splitlines() if s.startswith(label+' ')]
            assert len(rows)==n
            out[label] = ['['+key+']', *rows]
        print(key, '160 schedules verified', flush=True)
        return out


if __name__ == '__main__':
    os.umask(0o077)
    if not __debug__ or git('rev-parse','--show-prefix'):
        raise SystemExit('Run at repository root with Python assertions enabled.')
    seen = {}
    trees = records('trees.csv','variant')
    for file, label, versions in [
        ('clock.txt','DUTY',['B5','Y','B6a','B6b','B6c','B6d','B6e','B6']),
        ('clockAA.txt','DUTY',['labAA']),
        ('relayAA.txt','RELAY',['labAA']),
        ('clockZ.txt','DUTY',['labZ']),
        ('relayZ.txt','RELAY',['labZ']),
        ('clockW.txt','DUTY',['labW']),
        ('relayW.txt','RELAY',['labW']),
        ('clockG.txt','DUTY',['labG']),
        ('clockI.txt','DUTY',['labI']),
        ('clockM.txt','DUTY',['labM']),
        ('relay.txt','RELAY',['B5','Y','B6a','labK','labM','B6b','B6c','B6d','B6e','B6']),
    ]:
        got = []
        for v in versions:
            if v not in seen:
                seen[v] = measure(v, trees[v])
            got.extend(seen[v][label])
        assert got == (HERE/file).read_text().splitlines(), file
        print(file, len(got)-len(versions), 'schedules match', flush=True)
    for v in ('B6c','labK'):
        other = 'labM' if v=='B6c' else 'B6a'
        assert seen[v]['DUTY'][1:]==seen[other]['DUTY'][1:]
    for v in ('labQ','labS','labT','labU','labV'):
        seen[v] = measure(v, trees[v])
    muted = []
    for key,v,label in [
        ('DARK','B6c','DARK'), ('LATE','B6c','LATE'), ('AGED','B5','AGED'),
        ('TAIL','B6c','AGED'), ('LABS','labS','DARK'), ('LABT','labT','DARK'),
        ('PRIOR','labT','LATE'), ('END','labT','AGED'),
        ('LABU','labU','DARK'), ('NOTICED','labU','LATE'), ('SWAP','labU','AGED'),
        ('GAP','B6c','GAP'),
        ('DARK2','B6d','DARK'), ('LATE2','B6d','LATE'),
        ('TAIL2','B6d','AGED'), ('GAP2','B6d','GAP'),
        ('DARK3','B6e','DARK'), ('LATE3','B6e','LATE'),
        ('TAIL3','B6e','AGED'), ('GAP3','B6e','GAP'),
        ('DARK4','B6','DARK'), ('LATE4','B6','LATE'),
        ('TAIL4','B6','AGED'), ('GAP4','B6','GAP')]:
        muted.extend(['['+key+']', *[s.replace(label+' ', 'DUTY ', 1)
            for s in seen[v][label][1:]]])
    assert muted == (HERE/'muted.txt').read_text().splitlines()
    for v, traces in seen.items():
        def duty(label):
            return [s.replace(label+' ', 'DUTY ', 1) for s in traces[label][1:]]
        base = duty('DUTY')
        expired = duty('AGED')
        assert expired[:16] == [s.replace('=true', '=false') for s in expired[16:]]
        if v in ('B6c','labS','labT','labU','labV'):
            src = v if v in ('B6c','labU','labV') else 'labT'
            assert traces['AGED'][1:]==seen[src]['AGED'][1:]
            assert base == seen['B6c']['DUTY'][1:]
        elif v not in ('B6','B6e','B6d','labW','labZ','labAA'):
            assert all(s.split(' timeline=')[1].split()[:2]==
                       b.split(' timeline=')[1].split()[:2] for s,b in
                       zip(expired,seen['B5']['AGED'][1:],strict=True)), v
        if v not in ('B6','B6e','B6d','labW','labZ','labAA','B6c','labQ','labS','labT','labU','labV'):
            assert duty('DARK') == base, v
        if v=='labQ':
            assert traces['DARK'][1:] == seen['labS']['DARK'][1:]
        if v in ('B6b','labK','labM','labQ','labS','labT'):
            assert traces['LATE'][1:] == seen['labT']['LATE'][1:], v
        elif v not in ('B6','B6e','B6d','labW','labZ','labAA','B6c','labU','labV'):
            assert duty('LATE') == base[:16], v
        if v in ('B6','B6e','B6d','labW','labZ','labAA','B6c','labV'):
            if v=='labV':
                for tag in ('DARK','LATE','AGED'):
                    assert traces[tag][1:] == seen['B6c'][tag][1:]
            assert duty('GAP')[:16]==duty('LATE')
            if v in ('B6c','B6d','B6e','B6','labW'):
                assert all(s.split(' timeline=')[1].startswith('0S 2.5G')
                           for s in duty('GAP')[16:])
        if v in ('labV','labU','labS','labT','labQ','B6b','B6a','B5','Y'):
            assert duty('GAP')[16:]==base[16:], v
    print(len(seen), 'trees, 160 tests per tree')
