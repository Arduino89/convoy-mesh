"""Replay each focused negative and its counterpart with the same test.
Only Dart controller/test files are varied, in a disposable worktree.
Use after rebuild.py, which reproduces the Git trees from patches.
"""
from pathlib import Path
import os
import csv
import hashlib
import re
import subprocess as sp
import sys
from tempfile import TemporaryDirectory
from contextlib import ExitStack
from replay import checkout, records, git

APP = Path('ConvoyMeshApp')
CTRL = Path('lib/ledger/shared_outing_controller.dart')
TEST = Path('test/shared_outing_controller_test.dart')
ROWS = [
    ('B5', 'B6a', 'B6 ', 4, 16),
    ('B6c', 'B6d', 'B6 keeps a slow list', 0, 1),
    ('B6d', 'B6e', 'B6 one missed announcement', 0, 2),
    ('B6e', 'labZ', 'B6 one missed announcement', 2, 2),
    ('labZ', 'labAA', 'B6 complementary roles after a 13 s split', 1, 1),
    ('labAA', 'B6', 'B6 complementary roles after 206.5 s apart', 1, 1),
]


def run(root, title):
    cmd = ['flutter', '--no-version-check', 'test', '--no-pub', '-r',
           'expanded', TEST, '--plain-name', title]
    trial = sp.run(cmd, text=True, cwd=root, stdout=sp.PIPE, stderr=sp.STDOUT)
    end = re.findall(r'(?m)^\d+:\d+ \+(\d+)(?: -(\d+))?: (All tests passed!|Some tests failed\.)$',
                     trial.stdout)
    assert len(end)==1, 'No unique Flutter completion, inspect locally'
    passed, failed, result=end[0]
    names=re.findall(r'(?m)^\d+:\d+ \+\d+ -\d+: (.*) \[E\]$',trial.stdout)
    failures=int(failed or 0)
    assert len(names)==failures and all(title in n for n in names)
    assert trial.returncode==int(failures!=0)
    assert result==('All tests passed!' if not failures else 'Some tests failed.')
    return int(passed), failures, hashlib.sha256('\n'.join(sorted(names)).encode()).hexdigest()


def report():
    if not __debug__ or git('rev-parse','--show-prefix'):
        raise SystemExit('Run at repository root with Python assertions enabled.')
    os.umask(0o077)
    trees=records('trees.csv','variant')
    base=trees['B6']['parent']
    w=csv.writer(sys.stdout,lineterminator='\n')
    w.writerow(['controller','test','selector','pass','fail','failedNamesSha256'])
    with TemporaryDirectory() as tmp, ExitStack() as stack:
        folder=Path(tmp)/'test'
        checkout(folder,base,stack,trees['B6'])
        root=folder/APP
        sp.run(['flutter','--no-version-check','pub','get','--offline','--enforce-lockfile'],
               cwd=root,stdout=sp.DEVNULL,check=True)
        for before, after, selector, ok, wrong in ROWS:
            spec=trees[after]['expectedTree']
            (root/TEST).write_bytes(sp.check_output(['git','show',f'{spec}:{APP/TEST}']))
            for v, expected in [(before,(ok,wrong)),(after,(ok+wrong,0))]:
                code=trees[v]['expectedTree']
                changed=git('diff','--name-only',base,code,'--',str(APP/'lib'),str(APP/'test'),
                            str(APP/'pubspec.lock'),str(APP/'pubspec.yaml')).splitlines()
                assert set(changed)<={str(APP/CTRL), str(APP/TEST)}
                (root/CTRL).write_bytes(sp.check_output(['git','show',f'{code}:{APP/CTRL}']))
                row=run(root,selector)
                w.writerow([v, after, selector, *row])
                sys.stdout.flush()
                assert row[:2]==expected, (v,after,selector,row[:2],expected)


if __name__=='__main__':
    report()
