"""Verify the exact public Gemini release. Work only on temporary copies."""
import csv
import hashlib
import pathlib
import shutil
import subprocess
import sys
import tempfile
import zipfile

Path = pathlib.Path
ARCHIVES = {
    'v1': (289915, '3b5d0f2cc8192644cc02ad1df991c302f80b431e7e67a31c80db6e9f03ca2a07'),
    'v2': (53120, 'c411d24ebce7a93629cdf5e057de2f381fe8458a24aa86315cfa739fefb3c353')
}
ROOT = 'a3a5150936a3d7191b661dd3a0f18730848ff98067b1e3ce8553df1f20367673'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify(src):
    assert sha(src / 'MANIFEST_DELIVERY_SHA256.txt') == ROOT
    for manifest in sorted(src.rglob('MANIFEST*.txt')):
        rows = manifest.read_text().splitlines()
        for row in rows:
            expected, path = row.split(maxsplit=1)
            assert sha(manifest.parent / path) == expected, path
        print(manifest.name, len(rows), 'OK')
    for v, (size, digest) in ARCHIVES.items():
        path, = (src / 'archives').glob('*' + v + '.zip')
        assert (path.stat().st_size, sha(path)) == (size, digest)
        with zipfile.ZipFile(path) as z:
            assert sorted(z.namelist()) == sorted(str(f.relative_to(src / v))
                for f in (src / v).rglob('*') if f.is_file())
            for name in z.namelist():
                assert z.read(name) == (src / v / name).read_bytes()
            print(v, digest, len(z.namelist()), 'identical')


def replay(src):
    verify(src)
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        for v in ARCHIVES:
            shutil.copytree(src / v, tmp, dirs_exist_ok=True)
        for script in ('benchmark/run_all_benchmarks.py',
                       'benchmark_v2_wifi_first/verify_v1_ablation.py',
                       'benchmark_v2_wifi_first/run_wifi_first_benchmarks.py'):
            for out in (tmp / script).parent.glob('output/*'):
                if script.startswith('benchmark/') or script.endswith('verify_v1_ablation.py'):
                    out.unlink()
            p = subprocess.run([sys.executable, '-B', script], cwd=tmp, stdout=subprocess.PIPE, text=True)
            if p.returncode:
                print(p.stdout[-1200:])
                p.check_returncode()
            print(script, 'OK')
        for f in sorted(src.glob('v*/benchmark*/output/*')):
            new = tmp / f.relative_to(f.parents[2])
            assert new.is_file() and new.stat().st_size
            if f.suffix != '.csv':
                continue
            if sha(f) == sha(new):
                print(f.name, 'identical')
                continue
            def table(path):
                with path.open() as stream:
                    return list(csv.DictReader(stream))
            old, rows = table(f), table(new)
            assert len(old) == len(rows) and rows
            changes = sorted(k for k in old[0] if any(a[k] != b[k] for a, b in zip(old, rows)))
            print(f.name, 'changed:', ', '.join(changes))
            for a, b in zip(old, rows):
                if f.name in ('results_wifi_live.csv', 'results_wifi_history_sync.csv') and a.get('protocol', '').startswith(('C7.', 'C9.', 'CM-P10')):
                    key = 'total_wire_bytes' if 'total_wire_bytes' in a else 'total_wire_bytes_tx'
                    assert a[key] == b[key], (a, b)
                if a.get('case_name', '').startswith('H2.') or a.get('scenario') == 'walking' and 'total_wire_bytes_tx' in a:
                    print(a.get('protocol'), b.get('total_wire_bytes', b.get('total_wire_bytes_tx')))
        for name in ('results_theoretical_bounds', 'results_ble_live_and_catchup',
                     'v2_rf_range_comparison', 'v2_idle_breakeven_curve'):
            f, = src.rglob(name + '.csv')
            assert sha(f) == sha(tmp / f.relative_to(f.parents[2])), name
        # A fresh v1 execution changes DER sizes used by the ablation script.
        # Retest on the frozen input specified in that script's documentation.
        shutil.copytree(src / 'v1/benchmark/output', tmp / 'benchmark/output', dirs_exist_ok=True)
        (tmp / 'benchmark_v2_wifi_first/output/v2_ablation_breakdown.csv').unlink()
        subprocess.run([sys.executable, '-B', 'benchmark_v2_wifi_first/verify_v1_ablation.py'],
                       stdout=subprocess.PIPE, cwd=tmp, check=True)
        f, = src.rglob('v2_ablation_breakdown.csv')
        assert sha(f) == sha(tmp / f.relative_to(f.parents[2])), f.name
        print('Frozen v1 -> ablation identical')


if __name__ == '__main__':
    if not __debug__:
        raise SystemExit('Run without -O')
    replay(Path(sys.argv[1]).resolve())
