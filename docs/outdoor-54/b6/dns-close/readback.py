"""Offline field check for the expected P1 EU pair. No network or raw property export."""
import datetime
import json
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'dns-eu'))
from verify import (COVER, HEX, MANIFEST, META, START, SUMMARY, TURN, TURN_KEYS, UUID,
                    WINDOW, WINDOW_KEYS, integer, require, unique, utc, verify)

LIMIT = 32
MAX_ROWS = 8192
# Preserve original JSON scalar types. An absent key has empty JSONExtractRaw.
COLUMNS = sorted((META | MANIFEST | COVER | TURN_KEYS | WINDOW_KEYS) - {'distinct_id'})
BLOCKED = ['tester_alias', 'group_corr_id', 'radio_trace_v2', 'tester_id', 'self_geometry']
ERRORS = (ValueError, KeyError, TypeError, IndexError, AttributeError, StopIteration,
          RecursionError, OverflowError, OSError)


def instant(t):
    return datetime.datetime.fromisoformat(utc(t).replace('Z', '+00:00'))


def bounds(pair):
    require(type(pair) is list and len(pair) == 2)
    return integer(pair[0]), integer(pair[1], pair[0])


def expected(plan):
    require(set(plan) == {'project_id', 'build_commit', 'app_version', 'trial', 'sides', 'return_ms'})
    require(integer(plan['project_id']) == 330212)
    require(re.fullmatch(r'[0-9a-f]{40}', plan['build_commit']))
    require(re.fullmatch(r'\d{1,3}\.\d{1,3}\.\d{1,3}-outdoor\+[1-9]\d{0,6}', plan['app_version']))
    require(plan['trial'] is None or re.fullmatch(HEX, plan['trial']))
    require(type(plan['sides']) is list and len(plan['sides']) == 2)
    if plan['return_ms'] is not None:
        bounds(plan['return_ms'])
    for side in plan['sides']:
        require(set(side) == {'installation_id', 'session_id', 'from_utc', 'to_utc', 'arm_ms', 'stop_ms'})
        require(re.fullmatch(HEX, side['installation_id']) and re.fullmatch(UUID, side['session_id']))
        require(instant(side['from_utc']) < instant(side['to_utc']))
        for key in ('arm_ms', 'stop_ms'):
            if side[key] is not None:
                bounds(side[key])
    for key in ('installation_id', 'session_id'):
        require(plan['sides'][0][key] != plan['sides'][1][key])


def query(plan, offset):
    """Emit only SQL for the authorized operator. No date, tag or event filter."""
    expected(plan)
    require(0 <= offset < MAX_ROWS and offset % LIMIT == 0)
    a, b = [s['session_id'] for s in plan['sides']]
    projection = ',\n      '.join(f"JSONExtractRaw(properties, '{k}')" for k in COLUMNS)
    forbidden = ' + '.join(f"JSONHas(properties, '{k}')" for k in BLOCKED)
    return f"""SELECT row_number() OVER (ORDER BY timestamp, uuid) AS rn,
    count() OVER () AS n, toString(uuid), toString(timestamp, 'UTC'), event, distinct_id,
    {forbidden} AS forbidden,
    [{projection}] AS cells
FROM events
WHERE properties.session_id IN ('{a}', '{b}')
ORDER BY timestamp, uuid LIMIT {LIMIT} OFFSET {offset}"""


HEADER = "rn|n|toString(uuid)|toString(timestamp, 'UTC')|event|distinct_id|forbidden|cells"


def connector_page(text):
    # The EU connector can return results as pipe-separated text even with
    # --json. Accept only the observed scalar representation, never eval().
    header, *lines = text.splitlines()
    require(header == HEADER and 1 <= len(lines) <= LIMIT)
    page = []
    for line in lines:
        rn, n, uid, ts, name, distinct, blocked, values = line.split('|')
        require(all(re.fullmatch(r'[0-9]{1,5}', s) for s in (rn, n, blocked)))
        require(values.startswith('[') and values.endswith(']'))
        cells = values[1:-1].split(', ')
        require(len(cells) == len(COLUMNS))
        require(all(re.fullmatch(r"""'["a-zA-Z0-9_+.-]{0,128}'""", s) for s in cells))
        page.append([int(rn), int(n), uid, ts, name, distinct, int(blocked),
                     [s[1:-1] for s in cells]])
    return page


def normalize(pages):
    """Consume complete HogQL results pages, ignoring no row, including those without a tag."""
    require(isinstance(pages, list) and 1 <= len(pages) <= MAX_ROWS // LIMIT)
    rows, total = [], None
    for page in pages:
        if isinstance(page, str):
            page = connector_page(page)
        require(isinstance(page, list) and 1 <= len(page) <= LIMIT)
        for record in page:
            require(type(record) is list and len(record) == 8)
            ordinal, n, uid, timestamp, name, distinct, forbidden, cells = record
            if total is None:
                total = integer(n, 1, MAX_ROWS)
            require(integer(n) == total and integer(ordinal) == len(rows) + 1 <= total)
            require(integer(forbidden) == 0 and name in (START, WINDOW, TURN, SUMMARY))
            require(type(cells) is list and len(cells) == len(COLUMNS))
            props = {'distinct_id': distinct}
            for key, raw in zip(COLUMNS, cells):
                require(type(raw) is str)
                if raw:
                    value = json.loads(raw, object_pairs_hook=unique)
                    require(type(value) in (str, bool, int))
                    props[key] = value
            # Query projects UTC explicitly. Never infer the local timezone.
            rows.append({'event': name, 'uuid': uid, 'properties': props, 'timestamp': utc(timestamp + 'Z')})
        require(len(page) == LIMIT or len(rows) == total)
    require(total == len(rows))
    return rows


def pinned(rows, plan):
    sides = {s['session_id']: s for s in plan['sides']}
    lo = {k: instant(s['from_utc']) for k, s in sides.items()}
    hi = {k: instant(s['to_utc']) for k, s in sides.items()}
    by_session = {k: {} for k in sides}
    for r in rows:
        p = r['properties']
        sid = p['session_id']
        require(sides[sid]['installation_id'] == p['installation_id'])
        require(p['app_version'] == plan['app_version'] and p['build_commit'] == plan['build_commit'])
        require(integer(p['version_code']) == int(plan['app_version'].split('+')[1]))
        require(lo[sid] <= instant(r['timestamp']) < hi[sid])
        by_session[sid].setdefault(r['uuid'], r)
    # Duplicate coherence and all sequence/manifest checks remain in the original verifier.
    return [sorted(items.values(), key=lambda e: integer(e['properties']['seq_no']))
            for items in by_session.values()]


def timeline(rows, side, turns):
    """Find one set of origins per phone. Never narrow the margins used by overlap()."""
    watch, dart, native, session, bucket = range(5)
    origins = [0] * 5
    scale = len(origins) + 1
    limits = []

    def before(a, t, b, u, *, rounded=False):
        # origin[a]+t <= origin[b]+u. For independently floored samples,
        # the bound is strict < u-t+1 ms. Integer ticks suffice: a simple
        # cycle has at most len(origins) edges, so this preserves its sign.
        limits.append((a, b, (u - t) * scale + (scale - 1 if rounded else 0)))

    lo, hi = bounds(side['arm_ms'])
    for clock in (dart, native):
        before(watch, lo, clock, 0)
        before(clock, 0, watch, hi)
        before(clock, 0, session, 0)
        before(clock, 0, bucket, 0, rounded=True)
    # P9.begin samples the controller before starting BetaDiagnostics.
    before(bucket, 0, session, 0)
    start = rows[0]['properties']['elapsed_ms']
    before(session, start, native, turns[0]['p1_begin'], rounded=True)
    links = []
    for p in turns:
        if p['p1_up']:
            up, down = p['p1_up_ms'], p['p1_down_ms']
            before(native, accepted(p), dart, up)
            before(dart, down, native, p['p1_end'])
            links.extend((up, down))

    # Ordered contacts alternate up/down. Prefix counts and the checked
    # balance select exactly which transitions belong to each bucket.
    previous = elapsed = start
    edge = cursor = 0
    for r in rows:
        if r['event'] == TURN:
            break
        p = r['properties']
        if r['event'] == WINDOW:
            cut = edge + integer(p['windowMs'])
            before(session, previous, bucket, cut, rounded=True)
            before(bucket, cut, session, p['elapsed_ms'], rounded=True)
            count = p.get('linkUp', 0) + p.get('linkDown', 0)
            for stamp in links[cursor:cursor + count]:
                before(session, elapsed, dart, stamp, rounded=True)
                before(dart, stamp, session, p['elapsed_ms'], rounded=True)
                before(bucket, edge, dart, stamp, rounded=True)
                before(dart, stamp, bucket, cut, rounded=True)
            cursor += count
            edge, elapsed = cut, p['elapsed_ms']
        previous = p['elapsed_ms']  # intermediate manifests do not reset the bucket
    require(cursor == len(links))
    # Ordered native turns (including empty ones) must fit before the
    # final sample. Stop can initiate a delayed down, release and cleanup.
    for clock, stamp in ((native, turns[-1]['p1_end']), (watch, bounds(side['stop_ms'])[0])):
        before(clock, stamp, bucket, edge, rounded=True)
        # Also compare directly so rounding doesn't accumulate across clocks.
        before(clock, stamp, session, elapsed, rounded=True)

    # Difference constraints, Bellman-Ford from a common zero. A negative
    # cycle means the required offsets cannot all hold on this phone.
    for _ in origins:
        changed = False
        for a, b, limit in limits:
            if origins[a] > origins[b] + limit:
                origins[a] = origins[b] + limit
                changed = True
        if not changed:
            return
    raise ValueError()


def local(rows, side):
    turns, previous_link, balance = [], 0, 0
    previous_stamp = None
    for r in rows:
        t = instant(r['timestamp'])
        require(previous_stamp is None or t >= previous_stamp)
        previous_stamp = t
        p = r['properties']
        if r['event'] == WINDOW:
            require(p.get('finishError', 0) == 0)
            balance += p.get('linkUp', 0) - p.get('linkDown', 0)
            require(balance in (0, 1))
            if 'linked' in p:
                require(p['linked'] == balance)
        if r['event'] != TURN:
            require(not turns or (r['event'] == SUMMARY and p['final']))
            continue
        turns.append(p)
        begin, end = p['p1_begin'], p['p1_end']
        require(begin < end)
        require(p['p1_up'] in (0, 1) and p['p1_down'] == p['p1_up'])
        for key in ('adv', 'query'):
            stamp = p[f'p1_{key}_ms']
            require((begin <= stamp <= end) if p[f'p1_{key}'] else stamp == 0)
        if p['p1_up']:
            up, down = p['p1_up_ms'], p['p1_down_ms']
            require(previous_link <= up < down)
            previous_link = down
        else:
            require(p['p1_up_ms'] == p['p1_down_ms'] == 0)
    require(balance == 0)
    i = next(i for i, t in enumerate(turns) if t['p1_up'])
    positive = turns[i]
    # The detached BetaDiagnostics tail captures one immutable session time.
    duration = rows[-1]['properties']['elapsed_ms']
    require(all(t['elapsed_ms'] == duration for t in turns))
    require(previous_link - positive['p1_up_ms'] <= duration + 1)
    timeline(rows, side, turns)
    return positive, turns[i + 1:]


def accepted(t):
    return t['p1_adv_ms'] if t['p1_owner'] else t['p1_query_ms']


def overlap(sides, plan):
    """First unambiguous recovery interval. Bounds include capture uncertainty and drift."""
    origins = [bounds(s['arm_ms']) for s in plan['sides']]
    stops = [bounds(s['stop_ms']) for s in plan['sides']]
    back = bounds(plan['return_ms'])
    require(max(p['p1_up_ms'] + o[1] for (p, _), o in zip(sides, origins)) <
            min(p['p1_down_ms'] + o[0] for (p, _), o in zip(sides, origins)))
    require(max(p['p1_down_ms'] + o[1] for (p, _), o in zip(sides, origins)) < back[0])
    require(back[1] < min(s[0] for s in stops))
    for (_, later), arm, stop in zip(sides, origins, stops):
        for turn in later:
            if turn['p1_up']:
                # A contact already back before physical return is ambiguous.
                require(back[1] < turn['p1_up_ms'] + arm[0])
                require(turn['p1_up_ms'] + arm[1] < stop[0])
    candidates = []
    for a in sides[0][1]:
        for b in sides[1][1]:
            if a['p1_owner'] == b['p1_owner']:
                continue
            windows = list(zip((a, b), origins))
            begin = [max(back[i], *(accepted(p) + o[i] for p, o in windows)) for i in (0, 1)]
            end = [min(*(s[i] for s in stops), *(p['p1_end'] + o[i] for p, o in windows)) for i in (0, 1)]
            if begin[0] < end[1]:
                candidates.append((begin[0], begin[1], end[0], a['p1_turn'], b['p1_turn']))
    candidates.sort()
    _, latest_start, earliest_stop, a, b = candidates[0]
    require(latest_start < earliest_stop)
    require(len(candidates) == 1 or latest_start < candidates[1][0])
    return f'OVERLAP_CONDITIONAL turns={a},{b} minimum_ms={earliest_stop - latest_start}'


def check(plan, pages):
    expected(plan)
    rows = normalize(pages)
    paired = pinned(rows, plan)
    for name, stream in zip('AB', paired):
        turns = [r for r in stream if r['event'] == TURN]
        print(f'{name} unique_rows={len(stream)} turn_rows={len(turns)}')
    require(plan['trial'] is not None)
    verify(rows, plan['build_commit'], plan['app_version'], plan['trial'])
    sides = [local(rs, s) for rs, s in zip(paired, plan['sides'])]
    print('STRUCTURE_MATCHED')
    print(overlap(sides, plan))
    print('EVIDENCE_COMPLETE')


def read(fp):
    limit = 16 * 1024 * 1024
    raw = fp.read(limit + 1)
    require(len(raw) <= limit)
    return json.loads(raw, object_pairs_hook=unique)


if __name__ == '__main__':
    try:
        with open(sys.argv[1], 'rb') as f:
            plan = read(f)
        if len(sys.argv) == 4 and sys.argv[2] == '--query':
            print(query(plan, int(sys.argv[3])))
        else:
            require(len(sys.argv) == 2)
            check(plan, read(sys.stdin.buffer))
    except ERRORS:
        print('INCONCLUSIVE/RETRY_DIAG')
        sys.exit(1)
