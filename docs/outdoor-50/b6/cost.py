"""Compare equal 300 s intervals of isolation. Columns are per calendar means."""
import csv
from pathlib import Path
import statistics
import sys
from sweep import schedules


def aggregate(samples, roles=('scanner','successor','all')):
    for version in ('B5', 'Y', 'B6a', 'B6b','B6c','B6d','B6e','B6'):
        for role in roles:
            group = [(s, c) for (v, r, _), s, c in samples
                     if v == version and (role == r or role == 'all')]
            assert len(group) == (32 if role == 'all' else 16)
            values = []
            for slots, (scan, offer, starts, idle) in group:
                gaps = [b-a for a, b in zip([0]+[v for _, v in slots],
                                              [u for u, _ in slots]+[300000])]
                assert scan+offer+idle == 300
                values.append((scan, offer, scan+offer, starts, len(slots),
                               starts-len(slots), idle, max(gaps)//1000))
            means = [f'{statistics.fmean(col):.3f}' for col in zip(*values)]
            yield [version, role, len(group), *means, max(v[-1] for v in values)]


if __name__ == '__main__':
    data = list(schedules(Path(__file__).with_name('clock.txt')))
    writer = csv.writer(sys.stdout, lineterminator='\n')
    writer.writerow('version role n scan_s offer_s active_s starts scans offers idle_s longestNoScan_s peakNoScan_s'.split())
    writer.writerows(aggregate(data))
    previous = list(schedules(Path(__file__).with_name('relay.txt'),'RELAY'))
    writer.writerows(aggregate(previous, ('former',)))
