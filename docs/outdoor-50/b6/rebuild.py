"""Rebuild all references in a temporary Git index, without checking out files."""
import csv
import os
from pathlib import Path
from subprocess import check_output
from tempfile import TemporaryDirectory

here = Path(__file__).resolve().parent
env = dict(os.environ)


def git(*args):
    return check_output(['git', *args], env=env, text=True).strip()


def rebuild():
    assert not git('rev-parse', '--show-prefix'), 'Run at repository root'
    with TemporaryDirectory() as tmp:
        env['GIT_INDEX_FILE'] = str(Path(tmp) / 'index')
        with (here / 'trees.csv').open() as src:
            for v in csv.DictReader(src):
                git('read-tree', v['parent'])
                for patch in v['orderedPatches'].split():
                    git('apply', '--cached', str(here / patch))
                root = git('write-tree')
                assert root == v['expectedTree'], v['variant']
                app = git('rev-parse', root + ':ConvoyMeshApp')
                assert app == v['appTree'], v['variant']
                print(v['variant'], root, app)


if __name__ == '__main__':
    rebuild()
