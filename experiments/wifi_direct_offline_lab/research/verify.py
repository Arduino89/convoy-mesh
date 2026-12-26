"""Reconcile per-direction output with the committed scenario table."""
import csv
import sys
from itertools import groupby, permutations, product
from pathlib import Path

from paths import PROFILES, STEP, WALK


def key(r):
    return int(r['n']), r['scene'], r['profile'], int(r['seed'])


def check(summary, rows):
    n = key(summary)[0]
    assert len(rows) == n*(n-1)
    assert {(int(r['author']),int(r['receiver'])) for r in rows} == set(permutations(range(n),2))
    def total(field):
        return sum(int(r[field]) for r in rows)
    def percent(field, x, y):
        assert abs(100*x/y-float(summary[field])) < .006
    maximum = n*(n-1)*WALK//STEP
    percent('total', total('updates'), maximum)
    percent('possible', total('reachable'), maximum)
    percent('coverage', total('updates'), total('reachable'))
    percent('unknown15', total('unknown15'), total('reachable'))
    assert total('missing60') == int(summary['missing60'])
    assert sum(r['updates']=='0' for r in rows) == int(summary['never'])
    assert max(int(r['silenceMax']) for r in rows) == int(summary['silenceMax'])
    assert max(int(r['first'] or -1) for r in rows) == int(summary['firstMax'] or -1)
    assert all(int(r['updates']) <= int(r['reachable']) for r in rows)
    assert all(int(r['rtt95ms'] or 0) <= 5000 for r in rows)
    assert (summary['drain'] != '') == (total('missing60') == 0)


if __name__ == '__main__':
    source = Path(__file__).with_name('results.csv')
    with source.open() as f:
        baseline = {key(r):r for r in csv.DictReader(f)}
    assert set(baseline) == set(product((3,4,6,10,20),('dense','split','line','trail'),PROFILES,range(3)))
    if not sys.argv[1:]:
        sys.exit('Pass the detailed CSV file(s) emitted by paths.py')
    count = 0
    for name in sys.argv[1:]:
        with open(name) as f:
            for scenario, group in groupby(csv.DictReader(f), key):
                rows = list(group)
                check(baseline.pop(scenario), rows)
                count += len(rows)
    assert not baseline
    print(count, 'directed rows OK')
