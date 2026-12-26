"""Vary only the long offer under a delayed stop acknowledgement.

One isolated scanner, no failure, first release also delayed like the Slow
adapter. Times in ms. The stop takes place first. No start can occur before
ack. Formation, command scheduling and OS overhead are not modelled.
"""
import csv
import sys
from cycles import HERE
from envelope import holes
from omission import length, missing, brute, delta
from pairs import timelines
from pause import SEEDS


def scanner(draws, ack, offer):
    start = draws[0] * 1000 + ack
    end = start + max(28000, min(40000, 45000-start))
    yield start, end-16000, 'S'
    yield end-16000+ack, end, 'S'
    for draw in draws[1:]:
        for pause, duration, k in ((1000, offer, 'G'), (1000, 16000, 'S'),
                                   (16000-offer+draw*1000, 16000, 'S')):
            start = end + max(pause, ack)
            if start >= 300000:
                return
            end = min(start+duration, 300000)
            yield start, end, k


def first_after_skip(row, at):
    active = [(a, b) for a,b in row if b>at]
    return next((a+7000-at for a,b in active[1:] if a+7000<b), None)


def measure():
    series = [list(map(int, row.split()))
              for row in (HERE/'narrow.txt').read_text().splitlines()[:16]]
    assert [row[0] for row in series] == SEEDS
    runs = dict(timelines(HERE/'clock.txt'))
    for ack in (0, 1000, 1500, 2000, 3000, 4500):
        base = {}
        for offer in (12000, 15000):
            total = no_skip = diff = seen = 0
            samples = []
            for seed, *j in series:
                plan = list(scanner(j, ack, offer))
                if ack==0 and offer==12000:
                    assert [(a//1000, b//1000, k) for a,b,k in plan]==runs['B6',False,seed]
                xs = [(a,b) for a,b,k in plan if k=='S']
                no_skip += length(holes(xs, 7000, 5000))
                miss = missing(xs, 7000, 0)
                if seed == 3:
                    for at in (90500, 104500):
                        due = first_after_skip(xs, at)
                        assert (due>=45000)==brute(xs, 7000, 0, at)
                        assert (due>=45000)==any(a<=at<b for a,b in miss)
                        samples.append(due)
                total += length(miss)
                if offer==12000:
                    base[seed] = miss
                common = delta(base[seed], miss)
                diff += length(miss)-common
                seen += length(base[seed])-common
            yield [ack, offer, len(series)*255001, no_skip, total, diff, seen, *samples]


if __name__ == '__main__':
    w = csv.writer(sys.stdout, lineterminator='\n')
    w.writerow('ackMs offerMs points no7plus5 skip7 worseThan12 betterThan12 lagFrom90500 lagFrom104500'.split())
    w.writerows(measure())
