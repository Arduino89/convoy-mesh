"""Synthetic bearer comparison. No Android, no physical measurements."""
import csv
import sys
from collections import Counter, deque
from functools import lru_cache
from itertools import combinations, permutations
from pathlib import Path
from random import Random

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from scalability import BACKLOG, PAGE, STEP, WALK, END, schedule, percentile

# k = simultaneous point-to-point interfaces, not number of clients in a GO.
# Profile: degree, setup ticks, hop ms (one way), TX budget per node/tick.
PROFILES = {
    'turn3': (2, 2, 60, 65536), 'star4': (3, 2, 60, 65536),
    'one': (1, 2, 60, 65536), 'local': (2, 2, 60, 65536),
    'two': (2, 2, 60, 65536), 'three': (3, 2, 60, 65536),
    'tree2': (2, 2, 60, 65536), 'tree3': (3, 2, 60, 65536),
    'treebusy': (3, 6, 180, 16384), 'tight': (3, 6, 180, 16384),
    'short': (3, 2, 60, 65536), 'shortbusy': (3, 6, 180, 16384),
    'mixed': (3, 2, 60, 65536), 'busy': (3, 6, 180, 16384),
}


@lru_cache(maxsize=256)
def paths(n, edges):
    adj = [[] for _ in range(n)]
    for x, y in edges:
        adj[x].append(y)
        adj[y].append(x)
    out = {}
    for src in range(n):
        q = deque([(src,)])
        seen = {src}
        while q:
            route = q.popleft()
            for y in adj[route[-1]]:
                if y not in seen:
                    seen.add(y)
                    out[src, y] = route + (y,)
                    q.append(route + (y,))
    for a,b in out:
        if a < b:
            out[b,a] = out[a,b][::-1]
    return out


def matching(heard, links, limits, priorities, tick):
    # Local mutual proposals; oracle component labels model a settled
    # membership exchange. A spare third path may close a cycle.
    used = Counter(x for edge in links for x in edge)
    connected = paths(len(limits), tuple(sorted(links)))
    best = {}
    for edge in heard - links.keys():
        a, b = edge
        if any(used[x] >= limits[x] for x in edge):
            continue
        cycle = edge in connected
        if cycle and min(limits[a], limits[b]) < 3:
            continue
        score = (cycle, max(used[a], used[b]), priorities[edge])
        for x in edge:
            if x not in best or score < best[x][0]:
                best[x] = score, edge
    for a, (_, edge) in best.items():
        if a == edge[0] and best[edge[1]][1] == edge:
            links[edge] = tick


def forest(heard, links, limits, priorities, tick, setup, compact):
    # Equivalent to a minimum reduction over each component and a mutual
    # choice. The canonical label is just a partition key, never a coordinator.
    n = len(limits)
    active = tuple(sorted(e for e, since in links.items() if tick-since >= setup*STEP))
    routes = paths(n, active)
    label = [next((y for y in range(x) if (x,y) in routes), x) for x in range(n)]
    assert len(set(label)) == n-len(active)
    busy = {label[x] for e in links if e not in active for x in e}
    used = Counter(x for edge in links for x in edge)
    best = {}
    radius = [0]*n
    if compact:
        for (x,y), route in routes.items():
            radius[x] = max(radius[x], len(route)-1)
    for a,b in heard:
        if label[a] == label[b] or label[a] in busy or label[b] in busy:
            continue
        if used[a] >= limits[a] or used[b] >= limits[b]:
            continue
        cost = radius[a]+radius[b] if compact else max(used[a],used[b])
        offer = (cost, priorities[a,b], a, b)
        for key in (label[a],label[b]):
            if key not in best or offer < best[key]:
                best[key] = offer
    for key, offer in best.items():
        _, _, a, b = offer
        if label[a] == key and best[label[b]] == offer:
            links[a,b] = tick


def experiment(n, scene, profile, seed, details):
    k, setup, hop, budget = PROFILES[profile]
    nodes = range(n)
    pairs = list(permutations(nodes, 2))
    possible = list(combinations(nodes, 2))
    if scene in ('line', 'trail'):
        possible = [(x,y) for x,y in possible if y-x <= (1 if scene == 'line' else 2)]
    limits = [1 if profile == 'mixed' and x == n//2 else k for x in nodes]
    rng = Random(seed)
    priorities = {edge: rng.random() for edge in possible}
    calendar = schedule(n, k+1, seed, 60)
    merges = profile in ('tree2', 'tree3', 'treebusy', 'tight', 'short', 'shortbusy')
    direct = profile in ('turn3', 'star4')
    groups = []
    links, circuits = {}, {}
    observations = {p: [] for p in pairs}
    opportunities, supported, stale = Counter(), Counter(), Counter()
    archive = [[BACKLOG if a == b else 0 for b in nodes] for a in nodes]
    cursor = [0]*n
    data = live = starts = negotiations = slow = full = peak = 0
    lost = healed = reunion = drain = None
    last_service = Counter()
    former = set()
    waiting = set()
    victim = None
    for t in range(0, END, STEP):
        if t < WALK:
            for a in nodes:
                archive[a][a] += 1
        # Same availability across competitors. Remove creator, then a
        # high-degree radio participant (actual GO for disjoint stars).
        if t == 450:
            deg = Counter(x for e in links if t-links[e] >= setup*STEP for x in e)
            victim = (next((g[0] for g in groups if deg[g[0]]), 0) if direct and groups else
                      max(nodes, key=lambda x: (deg[x], -x)))
            former = {x for e in links if victim in e and t-links[e] >= setup*STEP for x in e if x != victim}
            waiting = former.copy()
            lost = t
        absent = set()
        if 180 <= t < 240:
            absent.add(0)
        if 450 <= t < 510:
            absent.add(victim)
        if any(start <= t < start+25 for start in (300, 930, 1050)):
            absent.add(n-1)
        cut = scene != 'dense' and 600 <= t < 780
        heard = {(a,b) for a,b in possible if a not in absent and b not in absent
                 and not (cut and a < n//2 <= b)}
        reach = paths(n, tuple(sorted(heard)))
        links = {e: when for e, when in links.items() if e in heard}
        before = len(links)
        if direct:
            if t % 60 == 0 and not (len(links) == n-1 and n <= k+1):
                links.clear()
                groups = next(calendar)
                before = 0
                for group in groups:
                    for peer in group[1:]:
                        e = tuple(sorted((group[0], peer)))
                        if e in heard:
                            links[e] = t
        elif merges:
            forest(heard, links, limits, priorities, t, setup, profile.startswith('short'))
        else:
            matching(heard, links, limits, priorities, t)
        assert all(v <= limits[x] for x,v in Counter(x for e in links for x in e).items())
        starts += len(links)-before
        edges = tuple(sorted(e for e, since in links.items() if t-since >= STEP*setup))
        routes = paths(n, edges)
        if profile == 'local':
            routes = {p:r for p,r in routes.items() if len(r) == 2}
        assert routes.keys() <= reach.keys()
        if t < WALK:
            opportunities.update(reach.keys())
        # Fresh transcript on each path change, including reuse of endpoints.
        circuits = {p:r for p,r in circuits.items() if routes.get(p) == r}
        tx = [0]*n
        work = list(routes)
        rng.shuffle(work)  # prevent a permanent advantage to low IDs
        if profile in ('tight','shortbusy'):
            work.sort(key=lambda p: last_service[p])
        allowance = budget*3//4 if profile in ('tight','shortbusy') else budget
        opening = {}
        for p in work:
            r = routes[p]
            distance = len(r)-1
            established = p in circuits
            if not established and p[0] > p[1]:
                continue
            # Reserve both directions of each challenge, incl. tunnel.
            response, pulse = ((142,22) if distance == 1 else (164,44))
            if not established:
                # Half a bidirectional known-authority handshake plus framing.
                response, pulse = 600, 600
            cost = [response] + [response+pulse]*(distance-1) + [pulse]
            if any(tx[x]+c > allowance for x,c in zip(r,cost)):
                full += 1
                continue
            for x,c in zip(r,cost):
                tx[x] += c
            live += sum(cost)
            if not established:
                negotiations += 1
                opening[p] = r
                opening[p[::-1]] = routes[p[::-1]]
                continue
            rtt = 2*distance*hop
            if rtt > 5000:
                slow += 1
                continue
            last_service[p] = t
            if lost is not None and former:
                waiting.discard(p[1])
                if not waiting and healed is None:
                    healed = t-lost
            if t < WALK:
                observations[p].append((t,rtt))
                supported[p] += 1
        if lost is not None and former and reunion is None and all(
                (x,y) in circuits for x,y in permutations(former,2)) and healed is not None:
            reunion = t-lost
        circuits.update(opening)
        if t < WALK:
            for p in reach:
                log = observations[p]
                if not log or (t-log[-1][0])*1000 + log[-1][1] > 15000:
                    stale[p] += 1
        # Compare identical store-and-forward on active physical edges only.
        # Sender round robin over (author, neighbour), reserved after live.
        neighbours = [[] for _ in nodes]
        for a,b in edges:
            neighbours[a].append(b)
            neighbours[b].append(a)
        writes = []
        for x, adjacent in enumerate(neighbours):
            size = len(adjacent)*n
            slots = 4
            for off in range(size):
                j = (cursor[x]+off) % size
                a, idx = divmod(j, len(adjacent))
                y = adjacent[idx]
                count = min(PAGE, archive[x][a]-archive[y][a], (budget-tx[x])//116)
                if count <= 0:
                    continue
                writes.append((y,a,archive[y][a]+count))
                data += 116*count
                tx[x] += 116*count
                slots -= 1
                if not slots:
                    break
            if size:
                cursor[x] = (j+1) % size if not slots else (cursor[x]+1) % size
        for y,a,end in writes:
            archive[y][a] = max(archive[y][a],end)
        peak = max(peak,max(tx))
        if t >= WALK-STEP:
            missing = sum(archive[a][a]-archive[y][a] for a,y in pairs)
            if t == WALK-STEP:
                pending = missing
            if not missing and drain is None:
                drain = t+STEP-WALK
    assert min(opportunities.values()) > 0 and len(opportunities) == len(pairs)
    assert peak <= budget and missing >= 0
    assert all(supported[p] <= opportunities[p] for p in pairs)
    waits, gaps, delays, silences, fractions, ages = [], [], [], [], [], []
    for p in pairs:
        times = [t for t,_ in observations[p]]
        gap = [b-a for a,b in zip(times,times[1:])]
        silence = max(b-a-STEP for a,b in zip([-STEP]+times,times+[WALK]))
        fraction = 100*len(times)/opportunities[p]
        age = [rtt for _,rtt in observations[p]]
        if times:
            waits.append(times[0])
        ages.extend(age)
        gaps.extend(gap)
        fractions.append(fraction)
        silences.append(silence)
        delays.append(stale[p])
        if details:
            details.writerow([n,scene,profile,seed,*p,opportunities[p],len(times),stale[p],
                              times[0] if times else None,percentile(gap),max(gap,default=None),
                              silence,percentile(age),archive[p[0]][p[0]]-archive[p[1]][p[0]]])
    def percent(num, den):
        return round(100*num/den,2)
    return dict(n=n, scene=scene, profile=profile, seed=seed,
                total=percent(sum(supported.values()),len(pairs)*WALK//STEP),
                possible=percent(sum(opportunities.values()),len(pairs)*WALK//STEP),
                coverage=percent(sum(supported.values()),sum(opportunities.values())),
                worst=round(min(fractions),2), never=len(pairs)-len(waits),
                unknown15=percent(sum(delays),sum(opportunities.values())),
                firstMax=max(waits,default=None), gap95=percentile(gaps),
                silenceMax=max(silences), rtt95ms=percentile(ages),
                former=len(former), resume=healed, reunion=reunion,
                missing20=pending, drain=drain, missing60=missing,
                starts=starts, circuits=negotiations, late=slow, skipped=full,
                liveB=live, dataB=data, peakB=peak)


if __name__ == '__main__':
    details = None
    if len(sys.argv)>1:
        details = csv.writer(open(sys.argv[1],'w'),lineterminator='\n')
        details.writerow('n scene profile seed author receiver reachable updates unknown15 first gap95 gapMax silenceMax rtt95ms missing60'.split())
    out = None
    for n in (3,4,6,10,20):
        for scene in ('dense','split','line','trail'):
            for profile in (sys.argv[2:] or PROFILES):
                for seed in range(3):
                    row = experiment(n,scene,profile,seed,details)
                    if out is None:
                        out = csv.DictWriter(sys.stdout,row,lineterminator='\n')
                        out.writeheader()
                    out.writerow(row)
