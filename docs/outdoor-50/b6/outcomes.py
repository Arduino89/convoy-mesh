"""Keep first attempts separate from new trials and diagnostic variants."""
import csv
from pathlib import Path
import sys
from compare import comparisons

HERE = Path(__file__).parent


def peak(batch, column):
    return max((int(row[column]) for row in batch if row[column]),default='')


def report():
    with (HERE/'return.csv').open() as f:
        data={x['id']:x for x in csv.DictReader(f)}
    with (HERE/'compare.csv').open() as f:
        matched=list(csv.DictReader(f))
    assert len(matched)==19 and {r['case'] for r in matched} == {x[0] for x in comparisons(data)}
    out=csv.writer(sys.stdout,lineterminator='\n')
    out.writerow('app trials peers222 within45 continuousPairAtAuth firstSix complete maxRecoveryMs maxFirstSixMs verifiedMoves maxMoveMs minSteadyMs staleLists invalidFlags sas'.split())
    labels=[k[:-2] for k in matched[0] if k.endswith('Id')]
    for label in labels:
        batch=[data[r[label+'Id']] for r in matched]
        assert len({r['id'] for r in batch})==len(batch)
        auth=[r for r in batch if r['peers']=='222']
        timely=[r for r in auth if int(r['observedMs'])<=45000]
        pair=[r for r in timely if r['kept']==r['fresh']=='true']
        starts=[r for r in pair if r['matrixMs'] and int(r['matrixMs'])<=12000]
        success=[r for r in batch if r['stage']=='COMPLETE']
        assert all(r['result']=='PASS' and r in starts for r in success)
        out.writerow([label, len(batch), len(auth), len(timely), len(pair),
                      len(starts), len(success), peak(timely,'observedMs'),
                      peak(starts,'matrixMs'), sum(int(r['moves']) for r in starts),
                      peak(starts,'maxMoveMs'), min((int(r['steadyMs']) for r in success),default=''),
                      sum(int(r['late']) for r in batch), sum(r['invalid']!='false' for r in batch),
                      sum(r['sas']!='false' for r in batch)])


if __name__=='__main__':
    report()
