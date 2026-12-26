"""Match the preselected returns. Keep every failure, including post-auth."""
import csv
from pathlib import Path
import sys

KEYS = 'Early Delay End Abs Gap Mirror Six Seven Pre Handoff Before After Offer Listen Slip Long Tail Late Miss'.split()
OVERRIDES = {'Six': ('pB6','pY6'), 'Seven': ('pB7','pY7'), 'Late': ('lateB','lateY')}


def comparisons(data):
    for k in KEYS:
        b, y = OVERRIDES.get(k, ('b'+k, 'y'+k))
        ids = [b, y, 'n'+k, 'f'+k, 'z'+k, 't'+k, 'u'+k, 'm6'+k]
        group = [data[i] for i in ids]
        assert [x['app'] for x in group] == ['B5', 'Y', 'B6a', 'B6b','B6c','B6d','B6e','B6']
        assert all(x['bank'] == 'Bank' for x in group)
        for field in ('role','seed','backTargetMs','lagMs','skip'):
            assert len({x[field] for x in group}) == 1, (k, field)
        if k in ('Early', 'Delay'):
            # Same end of the guided window, now composed of two sessions.
            assert [x['afterScan'] for x in group] == ['1','1','2','2','2','2','2','2']
            mode = 'guidedEnd'
        elif k == 'End':
            # Different calendar time. Abs is its fixed-time counterpart.
            assert all(x['afterScan'] == '3' for x in group)
            mode = 'thirdClose'
        else:
            assert all(x['afterScan'] == '0' for x in group)
            mode = 'elapsed'
        yield [k, mode, *(group[0][field] for field in
                           ('role','seed','backTargetMs','lagMs','skip')),
               *(item for x in group for item in
                 (x['id'], x['returnMs'], x['observedMs'], x['stage']))]


if __name__ == '__main__':
    with Path(__file__).with_name('return.csv').open() as f:
        data = {x['id']: x for x in csv.DictReader(f)}
    out = csv.writer(sys.stdout, lineterminator='\n')
    out.writerow('case anchor role seed targetMs lagMs skip'.split() + [
        p+s for p in ['B5','Y','B6a','B6b','B6c','B6d','B6e','B6'] for s in ['Id','ReturnMs','ObservedMs','Stage']])
    out.writerows(comparisons(data))
