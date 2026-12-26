"""Run a recorded field50 batch from the repository root, offline."""
import argparse
import csv
import hashlib
import os
from pathlib import Path
import shlex
import shutil
import subprocess as sp
from tempfile import TemporaryDirectory
from contextlib import ExitStack

HERE = Path(__file__).resolve().parent
LAB = Path('experiments/wifi_direct_offline_lab/field50')
OLD = 'b292a7e79a1246bf8bde92a3204d24f366152966'


def git(*args):
    return sp.check_output(['git', *args], text=True).strip()


def records(file, key):
    with (HERE / file).open() as src:
        return {r[key]: r for r in csv.DictReader(src)}


def checkout(path, parent, stack, row=None):
    git('worktree', 'add', '-q', '--detach', str(path), parent)
    stack.callback(git, 'worktree', 'remove', '--force', str(path))
    if row:
        for patch in row['orderedPatches'].split():
            git('-C', str(path), 'apply', '--index', str(HERE / patch))
        assert git('-C', str(path), 'write-tree') == row['expectedTree']
        if row['orderedPatches']:
            # A local, detached revision is needed for gate.sh's clean check.
            git('-C', str(path), '-c', 'user.name=Replay', '-c',
                'user.email=noreply@github.com', 'commit', '-qm',
                'Local field50 replay', '--no-gpg-sign')
        assert git('-C', str(path), 'rev-parse', 'HEAD^{tree}') == row['expectedTree']
        assert git('-C', str(path), 'rev-parse', 'HEAD:ConvoyMeshApp') == row['appTree']
    return git('-C', str(path), 'rev-parse', 'HEAD')


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('batch', help='id from runs.csv')
    parser.add_argument('kit', type=Path)
    parser.add_argument('--net', type=int, help='free loopback subnet, 10..254')
    parser.add_argument('--out', type=Path, help='new private directory for gate summary')
    args = parser.parse_args()
    if not __debug__ or git('rev-parse', '--show-prefix'):
        raise SystemExit('Run at repository root with Python assertions enabled.')
    if args.out and (args.out.exists() or not args.out.parent.is_dir()):
        parser.error('Choose an unused path under an existing directory')
    row = records('runs.csv', 'id')[args.batch]
    trees = records('trees.csv', 'variant')
    net = int(row['net']) if args.net is None else args.net
    if not 10 <= net <= 254 or not args.kit.is_dir():
        parser.error('Invalid net or kit')
    env = {k: v for k, v in os.environ.items() if not k.startswith(('B6_', 'B5_', 'BANK_'))}
    for item in shlex.split(row['parameters']):
        key, value = item.split('=', 1)
        assert key.startswith('B6_')
        env[key] = value
    env.update(FIELD_SQL='1', BANK_NET=str(net), B5_LEAD_MS=row['leadMs'],
               B5_RX_MS=row['rxMs'],
               JAVA_OPTS='-Xmx850m -XX:TieredStopAtLevel=1 -XX:ActiveProcessorCount=2')
    with TemporaryDirectory() as tmp, ExitStack() as stack:
        app, old, bank = (Path(tmp) / s for s in ('app', 'old', 'bank'))
        for dest, key in [(bank, 'bank'), (app, 'app')]:
            tree = trees[row[key]]
            checkout(dest, tree['parent'], stack, tree)
        checkout(old, OLD, stack)
        env['SOURCE_SHA'] = git('-C', str(app), 'rev-parse', 'HEAD')
        cmd = ['bash', str(bank / LAB / 'gate.sh'), str(app / 'ConvoyMeshApp'),
               str(old / 'ConvoyMeshApp'), str(args.kit.resolve()), *row['cases'].split()]
        print('Recorded exit', row['exit'], 'for', row['id'], flush=True)
        status = sp.call(cmd, env=env)
        found = list((app / 'ConvoyMeshApp/build').glob('field50.*/summary.txt'))
        if len(found) != 1:
            raise SystemExit('No unique receipt. Setup or execution incomplete.')
        summary = found[0]
        checksum = summary.with_suffix('.sha256')
        assert hashlib.sha256(summary.read_bytes()).hexdigest() == checksum.read_text().split()[0]
        assert summary.read_text().endswith(f'cleanEnd=1\ngateExit={status}\n')
        if args.out:
            args.out.mkdir(mode=0o700)
            for path in [summary, checksum]:
                shutil.copyfile(path, args.out / path.name)
        print('New exit', status)
        return status


if __name__ == '__main__':
    raise SystemExit(main())
