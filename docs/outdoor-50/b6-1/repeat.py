"""Replay one B6.1 case from the technical checkout. Private output only."""
import argparse
from contextlib import ExitStack
from hashlib import sha256
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent/'b6'))
from replay import checkout, records, git, OLD, LAB

SOURCE = '4f3fb735d301684f6e4a7c569a05011e20e5078b'
APP = '06e4e1dec77b5b8a284d54ddf0a22b89c36b9019'
# bank, extra overlay, resulting Git tree, net, absent role, seed, return ms
CASES = {
    'candidate': ('Bank', '', '', 154, 'successor', 3, 295000),
    'long': ('Bank', 'long.patch', 'df5f781571db8068d8a43a3c58d74ec990111109', 155, 'scanner', 3, 620000),
    'relay': ('Former', 'relay.patch', '41adc79749422cb789f828c247ae93009b891962', 156, 'relay', 5, 320000),
    'full': ('Full', '', '', 182, 'successor', 3, 10000),
    'seven': ('Bank', '', '', 171, 'successor', 3, 10000),
    'controls': ('FourFinal', '', '', 186, '', 0, 0),
}
CONTROLS = 'loss transfer revoke withdraw b2Fence:021:5 b2Four:021:11'.split()


def settings(name):
    bank, patch, tree, net, role, seed, target = CASES[name]
    spec = records('trees.csv', 'variant')[bank].copy()
    if patch:
        spec['orderedPatches'] = (spec['orderedPatches']+' ../b6-1/'+patch).strip()
        spec['expectedTree'] = tree
    params = {} if not role else dict(B6_ROLE=role, B6_SEED=str(seed),
        B6_BACK_MS=str(target), B6_LAG_MS='7000', B6_AFTER_SCAN='0', B6_MISS='0')
    return spec, net, params


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('case', choices=CASES)
    parser.add_argument('kit', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--check-inputs', action='store_true')
    args = parser.parse_args()
    if not __debug__ or git('rev-parse', '--show-prefix'):
        raise SystemExit('Run from repository root with assertions enabled.')
    os.umask(0o077)
    spec, net, params = settings(args.case)
    assert git('rev-parse', SOURCE+':ConvoyMeshApp') == APP
    with TemporaryDirectory() as tmp, ExitStack() as stack:
        app, old, bank = (Path(tmp)/s for s in ('app','old','bank'))
        checkout(bank, spec['parent'], stack, spec)
        checkout(old, OLD, stack)
        checkout(app, SOURCE, stack)
        if args.check_inputs:
            print(args.case, spec['expectedTree'], APP)
            return 0
        args.output.mkdir(mode=0o700)
        env = {k:v for k,v in os.environ.items() if not k.startswith(('B5_', 'B6_', 'BANK_'))}
        env.update(params, FIELD_SQL='1', BANK_NET=str(net), SOURCE_SHA=SOURCE,
                   B5_RX_MS='60', B5_LEAD_MS='820',
                   JAVA_OPTS='-Xmx850m -XX:TieredStopAtLevel=1 -XX:ActiveProcessorCount=2')
        tests = CONTROLS if args.case=='controls' else ['b6Back:012:11']
        status = subprocess.call(['bash',bank/LAB/'gate.sh',app/'ConvoyMeshApp',
                                 old/'ConvoyMeshApp',args.kit.resolve(),*tests],env=env)
        summary, = (app/'ConvoyMeshApp/build').glob('field50.*/summary.txt')
        digest = summary.with_suffix('.sha256')
        assert sha256(summary.read_bytes()).hexdigest()==digest.read_text().split()[0]
        for path in (summary,digest):
            shutil.copyfile(path,args.output/path.name)
        assert summary.read_text().endswith(f'cleanEnd=1\ngateExit={status}\n')
        return status


if __name__ == '__main__':
    raise SystemExit(main())
