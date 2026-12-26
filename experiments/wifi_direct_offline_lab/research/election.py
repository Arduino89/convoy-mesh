"""Countercheck the compact forest rule by exchanging only neighbour messages.

Fixed epoch, mutually authenticated inputs, reliable synchronous rounds. IDs
stand for session-local labels. No radio, clock agreement or actual wire codec.
"""
from itertools import combinations
from random import Random

from paths import forest


def vote(n, heard, live, rank, capacity):
    peers = [set() for _ in range(n)]
    for a,b in live:
        peers[a].add(b)
        peers[b].add(a)
    # Distance-vector propagation on the current edges, reset each epoch.
    dist = [{x: 0} for x in range(n)]
    for _ in range(n):
        change = [d.copy() for d in dist]
        for x in range(n):
            for y in peers[x]:
                for z, cost in dist[y].items():
                    change[x][z] = min(change[x].get(z, n), cost+1)
        if change == dist:
            break
        dist = change
    # In discovery, exchange component tag, remaining slot and eccentricity.
    adv = [(min(d), len(peers[x]) < capacity, max(d.values())) for x,d in enumerate(dist)]
    blank = (3*n, 1, n, n)
    choice = [blank]*n
    for a,b in heard:
        if adv[a][0] != adv[b][0] and adv[a][1] and adv[b][1]:
            proposal = (adv[a][2]+adv[b][2], rank[a,b], a, b)
            for x in (a,b):
                choice[x] = min(choice[x], proposal)
    for _ in range(n):
        fresh = [min([choice[x]] + [choice[y] for y in peers[x]]) for x in range(n)]
        if choice == fresh:
            break
        choice = fresh
    return {(a,b) for a,b in heard if choice[a] == choice[b] and choice[a][2:] == (a,b)}


if __name__ == '__main__':
    count = 0
    for n in (3,4,6,10,20):
        for seed in range(10):
            rng = Random(seed)
            ranking = {p: rng.random() for p in combinations(range(n),2)}
            live = set()
            for step in range(30):
                # Churn, cuts and reunions. Keep only surviving physical edges.
                heard = {p for p in ranking if rng.random() < 0.8 and
                         not (10 <= step < 15 and p[0] < n//2 <= p[1])}
                live &= heard
                expected = dict.fromkeys(live, 0)
                forest(heard, expected, [3]*n, ranking, 10, 2, True)
                elected = vote(n, heard, live, ranking, 3)
                assert elected == expected.keys()-live
                live |= elected
                count += 1
    print(count, "agreement checks OK")
