"""Read the two aggregate HogQL result tables. No installation or trace input."""
import csv
import sys
from pathlib import Path


def table(path):
    data = Path(path).read_text(encoding="utf-8-sig").strip()
    delim = next(c for c in ("|", ",", "\t") if c in data.splitlines()[0])
    for row in csv.DictReader(data.splitlines(), delimiter=delim):
        yield {k: v if k == "side" else int(v) for k, v in row.items()}


def intersection(scan, ad, offset):
    # Join clock ahead by offset. Align both roles to the create clock.
    x = offset if scan["side"] == "join" else 0
    y = offset if ad["side"] == "join" else 0
    start = max(scan["scan"] - x, max(ad["ad"], ad["ready"]) - y)
    end = min(scan["cutoff"] - x, ad["cutoff"] - y)
    return max(0, end - start)


def analyse(align, windows):
    assert align["minOpens"] == align["maxOpens"] == 1
    assert align["minSAS"] == align["maxSAS"] == 1
    assert align["omittedMax"] == 0 and align["spread"] <= 1
    assert align["matched"] == 1 and align["service"] == 0 and align["up"] == 2
    low, high = align["low"], align["high"]
    assert low < high
    print(f"conditional clock offset {low}..{high} ms")
    # Expand outwards to the next 100 ms. Sensitivity, not a drift guarantee.
    low, high = low // 100 * 100, -(-high // 100) * 100
    print(f"sensitivity {low}..{high} ms")
    for w in windows:
        assert bool(w["scan"]) != bool(w["ad"])
        assert bool(w["ad"]) == bool(w["ready"])
        assert w["cutoff"] > max(w["scan"], w["ad"], w["ready"])
    assert len({(w["side"], w["att"]) for w in windows}) == len(windows) == 19
    for side, n in (("create", 6), ("join", 7)):
        scans = [w for w in windows if w["side"] == side and w["scan"]]
        ads = [w for w in windows if w["side"] != side and w["ad"]]
        assert len(scans) == n and len(ads) == 3
        # Minimum across the bracket occurs at an endpoint (tent function).
        bounds = [min(intersection(s, a, low), intersection(s, a, high))
                  for a in ads for s in scans]
        pos = sorted(b for b in bounds if b > 0)
        print(f"scanner={side} accepted={n} positive={len(pos)} "
              f"at_least_8s={sum(t >= 8000 for t in pos)} "
              f"total_lower_bound_ms={sum(pos)}")


if __name__ == "__main__":
    [clock] = table(sys.argv[1])
    analyse(clock, list(table(sys.argv[2])))
