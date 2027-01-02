"""Run the real Dart source guard on temporary inputs, never edit the candidate."""
from pathlib import Path
import subprocess as sp
from tempfile import TemporaryDirectory

old = '0211d69415c87ea210d38f5401e336541ff8e6f4'
base = '10d36cbd6c4c1c69fb075f6f48cc5c43f9d93f75'
adapter = 'android/app/src/main/kotlin/com/example/convoy_mesh/ConvoyWifiDirectLabAdapter.kt'
test = 'test/wifi_direct_android_sequence_test.dart'
target = 'native Stop cancels the pending reply and requests P2P cleanup'


def source(ref, path):
    return sp.check_output(['git', 'show', f'{ref}:ConvoyMeshApp/{path}'], text=True)


def check(name, kotlin, valid):
    (app / adapter).write_text(kotlin)
    run = sp.run(['flutter', '--no-version-check', 'test', '--no-pub', '-r', 'expanded',
                  test, '--plain-name', target], cwd=app, text=True,
                 stdout=sp.PIPE, stderr=sp.STDOUT, timeout=120)
    expected = '+1: All tests passed!' if valid else target + ' [E]'
    if (run.returncode != int(not valid) or expected not in run.stdout or
            (not valid and ('Expected:' not in run.stdout or test + ' ' not in run.stdout))):
        raise SystemExit(name + '\n' + run.stdout[-1200:])
    print(name, 'accepted' if valid else 'rejected by assertion', flush=True)


with TemporaryDirectory() as tmp:
    app = Path(tmp, 'ConvoyMeshApp')
    data = sp.check_output(['git', 'archive', base, 'ConvoyMeshApp'])
    sp.run(['tar', '-x', '-C', tmp], input=data, check=True)
    sp.run(['flutter', '--no-version-check', 'pub', 'get', '--offline', '--enforce-lockfile'],
           cwd=app, check=True, stdout=sp.DEVNULL)
    if source(old, test) != (app / test).read_text():
        raise SystemExit('unexpected base test')
    check('old guard, +54 adapter', source(old, adapter), True)
    (app / test).write_text(Path('ConvoyMeshApp', test).read_text())
    actual = source(base, adapter)
    check('new guard, +55 adapter', actual, True)
    stop = 'request("stopPeerDiscovery") { manager.stopPeerDiscovery(channel, it) }'
    cancel = 'request("cancelConnect") { manager.cancelConnect(channel, it) }'
    for name, before, after in (
        ('inverted order', stop + '\n        ' + cancel, cancel + '\n        ' + stop),
        ('missing cancel', cancel, ''),
        ('always null', stop, stop.replace('channel, it', 'channel, null')),
        ('disabled guard removed', 'local?.takeIf { it.enabled }?.request(name)', 'local?.request(name)'),
        ('early success', 'fun checkAbsent(remaining: Int) {', 'complete(true)\n            fun checkAbsent(remaining: Int) {'),
        ('group present accepted', 'if (group == null) "absent" else "present"', 'if (group != null) "absent" else "present"'),
    ):
        if actual.count(before) != 1:
            raise SystemExit('unexpected mutation target: ' + name)
        check(name, actual.replace(before, after), False)
