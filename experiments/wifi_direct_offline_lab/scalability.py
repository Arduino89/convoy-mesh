"""Offline +46 contact experiment. Python 3.11+, no radios or private data."""
import argparse
import csv
from collections import defaultdict
from itertools import permutations
from math import ceil
from random import Random

STEP, WALK, END = 5, 1200, 3600
BACKLOG, PAGE = 96, 32
# name, radio seats (owner included), policy, setup seconds, per-sender pages/tick
CASES = [
    ('sticky', 3, 'sticky', 10, 4),
    ('p9', 3, 'shuffle', 10, 4),
    ('fast', 3, 'shuffle60', 10, 4),
    ('plan2', 2, 'plan', 10, 4),
    ('plan3', 3, 'plan', 10, 4),
    ('long3', 3, 'long', 10, 4),
    ('plan4', 4, 'plan', 10, 4),
    ('plan6', 6, 'plan', 10, 4),
    ('slow3', 3, 'plan', 30, 4),
    ('thin3', 3, 'plan', 10, 1),
]


def percentile(xs, p=95):
    return sorted(xs)[ceil(len(xs)*p/100)-1] if xs else None


def schedule(n, cap, seed, period):
    """Common offline calendar. No knowledge of actual encounters or absences."""
    rng = Random(seed)
    due = defaultdict(lambda: -1)
    for turn in range(END//period):
        free = list(range(n))
        rng.shuffle(free)
        groups = []
        while len(free) > 1:
            a, b = min(permutations(free, 2), key=lambda ab: due[ab])
            group = [a, b]
            free.remove(a)
            free.remove(b)
            while free and len(group) < cap:
                # Take longest neglected edges, breaking ties by shuffled order.
                c = min(free, key=lambda x: sorted(due[x, y] for y in group))
                free.remove(c)
                group.append(c)
            for pair in permutations(group, 2):
                due[pair] = turn
            rng.shuffle(group)
            groups.append(group)
        yield groups


def simulate(n, case, seed, disrupted, pairs_csv=None):
    name, cap, policy, setup, pages = case
    roster = range(n)
    rng = Random(seed)
    period = 120 if policy == 'long' else 60
    scheduled = policy in ('plan', 'long')
    plan = schedule(n, cap, seed, period)
    joining = {}
    links = list(permutations(roster, 2))
    # Each entry is an exact contiguous prefix for one immutable author.
    have = [[BACKLOG if i == a else 0 for a in roster] for i in roster]
    cursor = defaultdict(int)
    last_peer, scale = [-1]*n, [1]*n
    updates, ages = defaultdict(list), defaultdict(list)
    opportunities, served = defaultdict(int), defaultdict(int)
    outages = [0]*n
    groups = []
    rotations = starts = breaks = hops = live = data = delivered = 0
    converged = missing = loss_at = recovery = None
    survivors = set()
    waiting = set()
    restored = None
    returned = None
    for t in range(0, END, STEP):
        if t < WALK:
            for a in roster:
                have[a][a] += 1
        if disrupted:
            if t >= 460 and loss_at is None:
                # Target an actual active owner, even if it is not the creator.
                active = [[x for x in g if joining.get(x, 0) <= t]
                          for g, ready, _ in groups if ready <= t]
                active = [g for g in active if len(g) >= 2]
                if active:
                    g = active[0]
                    outages[g[0]] = t + 60
                    loss_at = t
                    survivors = set(g[1:])
                    waiting = survivors.copy()
            if t == 780:
                outages[n-1] = 900
            if t in (210, 660, 1020):
                outages[1] = t + 25
        online = {a for a in roster if outages[a] <= t}
        keep = []
        for g, ready, deadline in groups:
            left = [x for x in g if x in online]
            if g[0] not in online or len(left) < 2:
                breaks += 1
            elif t >= deadline:
                rotations += 1
            else:
                if len(left) < len(g) and not scheduled and policy != 'shuffle60':
                    deadline = min(deadline, t+300)
                keep.append((left, ready, deadline))
        groups = keep
        free = sorted(online.difference(*(g for g, _, _ in groups)))
        # Replace a departed client without interrupting the survivor. For
        # scheduled partitions do not recruit outside the assigned group.
        if not scheduled or cap >= n:
            for index, (g, ready, deadline) in enumerate(groups):
                while len(g) < cap and free:
                    x = free.pop(0)
                    joining[x] = t + setup + STEP
                    g.append(x)
                    if len(g) == n:
                        groups[index] = (g, ready, END)
        if scheduled:
            proposed = [[a for a in group if a in free] for group in next(plan)] if t % period == 0 else []
        else:
            if policy != 'sticky':
                rng.shuffle(free)
            proposed = [free[i:i+cap] for i in range(0, len(free), cap)]
        for g in proposed:
            if len(g) < 2:
                continue
            starts += 1
            ready = t + setup + STEP
            for x in g:
                joining[x] = ready
                peer = g[1] if x == g[0] else g[0]
                scale[x] = min(4, scale[x]*2) if last_peer[x] == peer else 1
                last_peer[x] = peer
            if len(g) == n:
                deadline = END
            elif scheduled or policy == 'shuffle60':
                deadline = t + period
            else:
                deadline = t + setup + 300*min(scale[x] for x in g)
            groups.append((g, ready, deadline))

        assert sum(len(g) for g, _, _ in groups) == len(set().union(*(g for g, _, _ in groups)))
        pending = []
        for index, (g, ready, deadline) in enumerate(groups):
            if t < ready:
                continue
            g = [x for x in g if joining[x] <= t]
            if len(g) < 2:
                continue
            if loss_at is not None:
                waiting.difference_update(g)
                if restored is None and not waiting:
                    restored = t-loss_at
                if recovery is None and survivors <= set(g):
                    recovery = t-loss_at
            if disrupted and t >= 900 and n-1 in g and returned is None:
                returned = t-900
            idle = all(have[x] == have[g[0]] for x in g)
            if policy in ('sticky', 'shuffle') and len(g) < n and idle:
                lease = 180*min(scale[x] for x in g)
                if t >= ready-STEP+lease:
                    groups[index] = (groups[index][0], ready, t+STEP)
            for x, y in permutations(g, 2):
                updates[x, y].append(t)
                if t < WALK:
                    served[x, y] += 1
                cost = 1 if g[0] in (x, y) else 2
                hops += cost
                # One pulse and one full reply, including outer tunnel for clients.
                live += cost * (22+142 + (44 if cost == 2 else 0))
            # Bounded sender budget across destinations and authors. Snapshot
            # before applying writes prevents instantaneous transitive closure.
            for x in g:
                targets = [(y, a) for a in roster for y in g if y != x]
                first = cursor[x] % len(targets)
                remaining = pages
                for off in range(len(targets)):
                    j = (first+off) % len(targets)
                    y, a = targets[j]
                    size = min(PAGE, have[x][a]-have[y][a])
                    if size <= 0:
                        continue
                    pending.append((y, a, have[y][a]+size))
                    data += size * 116 * (1 if g[0] in (x, y) else 2)
                    cursor[x] = j+1
                    remaining -= 1
                    if not remaining:
                        break
        for y, a, end in pending:
            delivered += max(0, end-have[y][a])
            have[y][a] = max(have[y][a], end)
        if t < WALK:
            for pair in permutations(sorted(online), 2):
                opportunities[pair] += 1
                if updates[pair]:
                    ages[pair].append(t - updates[pair][-1])
        debt = sum(have[a][a]-have[y][a] for a, y in links)
        if t == WALK-STEP:
            missing = debt
        if not debt and t >= WALK-STEP and converged is None:
            converged = max(0, t+STEP-WALK)
    assert delivered + debt == n*(n-1)*(BACKLOG + WALK//STEP)
    assert not disrupted or loss_at is not None
    firsts, gaps, observed, shares, blackouts = [], [], [], [], []
    for pair in links:
        seen = [v for v in updates[pair] if v < WALK]
        intervals = [b-a for a, b in zip(seen, seen[1:])]
        blackout = max(b-a-STEP for a, b in zip([-STEP]+seen, seen+[WALK]))
        blackouts.append(blackout)
        if seen:
            firsts.append(seen[0])
        gaps.extend(intervals)
        observed.extend(ages[pair])
        shares.append(100*served[pair]/opportunities[pair])
        if pairs_csv:
            pairs_csv.writerow([n, name, seed, int(disrupted), *pair, len(seen), seen[0] if seen else None,
                                percentile(ages[pair], 50), percentile(ages[pair]), max(ages[pair], default=None),
                                percentile(intervals), max(intervals, default=None), blackout,
                                round(shares[-1], 2), len(updates[pair]), have[pair[0]][pair[0]]-have[pair[1]][pair[0]]])
    assert all(0 <= v <= 100 for v in shares)
    never = sum(not updates[p] for p in links)
    isolated = sum(not any(served[a,b] for a in roster if a != b) for b in roster)
    if n == 3 and cap >= 3 and not disrupted:
        assert max(firsts) == setup+STEP and max(gaps) == STEP and rotations == never == 0
    if n == 4 and policy == 'sticky' and not disrupted:
        assert never == 6 and debt > 0 and isolated == 1
    return dict(n=n, case=name, seed=seed, disruptions=int(disrupted),
                first95=percentile(firsts), firstMax=max(firsts), age50=percentile(observed, 50),
                age95=percentile(observed), ageMax=max(observed), gap95=percentile(gaps),
                gapMax=max(gaps), silenceMax=max(blackouts), never20=len(links)-len(firsts),
                never60=never, isolated20=isolated, coverage=round(sum(shares)/len(shares), 2),
                minCoverage=round(min(shares), 2), resume=restored, reunion=recovery, returnLast=returned, missing20=missing,
                drain=converged, missing60=debt, starts=starts, rotations=rotations, breaks=breaks,
                pulseHops=hops, liveBytes=live, dataBytes=data)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--pairs', help='optional CSV by author and receiver')
    parser.add_argument('--out', default='runs.csv')
    parser.add_argument('--seeds', type=int, default=3)
    args = parser.parse_args()
    from contextlib import ExitStack
    with ExitStack() as stack:
        pairs = None
        if args.pairs:
            pairs = csv.writer(stack.enter_context(open(args.pairs, 'w')), lineterminator='\n')
            pairs.writerow('n case seed disruptions author receiver samples20 first age50 age95 ageMax gap95 gapMax silenceMax coverage samples60 missing60'.split())
        output = stack.enter_context(open(args.out, 'w'))
        writer = None
        for n in (3, 4, 6, 10, 20):
            for case in CASES:
                for seed in range(args.seeds):
                    for loss in (False, True):
                        result = simulate(n, case, seed, loss, pairs)
                        if writer is None:
                            writer = csv.DictWriter(output, result, lineterminator='\n')
                            writer.writeheader()
                        writer.writerow(result)


if __name__ == '__main__':
    main()
