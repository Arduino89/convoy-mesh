"""Time budget on other first turns, at constant 300 s isolation.
Each row holds one role and 16 seeds. No radio, startup or RF model.
"""
import csv
from collections import defaultdict
from statistics import fmean
from pathlib import Path
import sys
from sweep import schedules
from envelope import holes


def measured():
    series = defaultdict(list)
    for (v, role, seed), slots, (scan, offer, starts, idle) in schedules(
            Path(__file__).with_name('muted.txt')):
        gaps = [b-a for a, b in zip([0]+[v for _, v in slots],
                                     [u for u, _ in slots]+[300000])]
        misses = [sum(b-a for a,b in holes(slots,7000,reserve))
                  for reserve in (0,5000)]
        series[v,role].append((scan, offer, starts, idle, max(gaps), *misses))
    for (v,r), xs in series.items():
        assert len(xs) == 16
        columns = list(zip(*xs))
        yield [v, r, len(xs), *(f'{fmean(c):.3f}' for c in columns[:4]),
               max(columns[4]), 255001*len(xs),
               sum(columns[5]), sum(columns[6])]


if __name__ == '__main__':
    w = csv.writer(sys.stdout, lineterminator='\n')
    w.writerow('trace role n scan_s offer_s starts idle_s peakNoScanMs returns miss7 miss7plus5'.split())
    w.writerows(measured())
