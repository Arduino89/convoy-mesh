"""Render a bounded, private HogQL query. No connection or writes."""
import argparse
from datetime import datetime, timedelta
from pathlib import Path
from string import Template

sql = Path(__file__).with_name("p9.hogql").read_text()
fmt = "%Y-%m-%d %H:%M:%S"

def render(start, end, version=53):
    a, b = [datetime.strptime(t, fmt) for t in (start, end)]
    if not a < b <= a + timedelta(days=1) or type(version) is not int or version < 53:
        raise ValueError("use a UTC interval <= 24 h and version >= 53")
    return Template(sql).substitute(start=a.strftime(fmt), end=b.strftime(fmt), ver=version)

def fixture():
    # Literal rows only. Two installations share a session ID and arrive
    # out of order. Conflicting, missing or mixed labels must never be guessed.
    raw = []
    def add(device, seq, label, rows='[]', event='p9_window'):
        raw.append(f"""  SELECT '{device}' AS inst, 's' AS sid, '53' AS ver, 'test' AS build,
          'cm_diag_{event}' AS kind, '{device}{seq}' AS eid, '{label}' AS label,
          {seq} AS seq, 0 AS omitted, JSONExtractArrayRaw('{rows}') AS rows""")
    add('A', 3, '', event='session_summary')
    add('A', 2, 'Peak One', '[[2,2,1,"query","late",-1,3,2,1],[2,2,1,"query","rejected",2,3,2,1],[3,3,1,"stop","received",-1,0,-1,-1]]')
    add('A', 1, 'Peak One', '[[1,1,1,"attempt","client",-1,0,-1,-1],[2,2,1,"query","timed_out",-1,3,2,1]]')
    add('A', 0, '', event='session_start')
    add('B', 1, 'Peak Two', '[[1,1,1,"attempt","owner",-1,0,-1,-1],[2,2,1,"createGroup","accepted",-1,1,2,1]]')
    add('C', 1, 'Lake East', '[[1,1,1,"attempt","client",-1,0,-1,-1],[2,2,1,"requestPeers","received",0,3,2,1],[3,3,2,"attempt","owner",-1,0,-1,-1]]')
    add('D', 1, 'Peak One')
    add('D', 2, 'Peak Two')
    add('E', 1, '')
    return 'WITH raw AS (\n' + '\n  UNION ALL\n'.join(raw) + '\n), sessions AS (' + sql.split('), sessions AS (', 1)[1]

if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--fixture', action='store_true')
    p.add_argument('--start', help='UTC YYYY-MM-DD HH:MM:SS inclusive')
    p.add_argument('--end', help='UTC YYYY-MM-DD HH:MM:SS exclusive')
    p.add_argument('--version', type=int, default=53)
    args = p.parse_args()
    if args.fixture:
        print(fixture())
    else:
        if not (args.start and args.end):
            p.error('supply --start and --end')
        print(render(args.start, args.end, args.version))
