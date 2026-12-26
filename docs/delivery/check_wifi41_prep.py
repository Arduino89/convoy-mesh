import copy
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess as sp
import tempfile
import yaml

repo = Path(__file__).resolve().parents[2]
source = '08c81c23f2accd226269d15f80c63e4ff5873d08'
branch = 'experiment/wifi-direct-offline-lab-20261121'
full_repo = 'Arduino89/convoy-mesh'
wf = yaml.load((repo/'docs/delivery/wifi41-owner-signing.yml.example').read_text(), Loader=yaml.BaseLoader)
assert wf['on'] == {'push': {'branches': [branch], 'paths': ['.github/convoy-wifi41-signing-request.json']}}
job = wf['jobs']['sign-and-upgrade']
assert job['environment'] == 'convoy-beta-signing'
assert job['steps'][1]['run'] == 'bash tools/wifi41_delivery_gate.sh'
assert [s['with']['path'] for s in job['steps'] if 'upload-artifact' in s.get('uses','')] == ['signed-41-receipt.json']
for step in job['steps']:
    if script := step.get('run') or step.get('with',{}).get('script'):
        sp.run(['bash','-n'], input=script, text=True, check=True)
installed_workflow = repo/'.github/workflows/wifi41-owner-signing.yml'
installed_request = repo/'.github/convoy-wifi41-signing-request.json'
if installed_workflow.exists():
    assert installed_workflow.read_bytes() == (repo/'docs/delivery/wifi41-owner-signing.yml.example').read_bytes()
if installed_request.exists():
    assert installed_workflow.exists()
    example = json.loads((repo/'docs/delivery/convoy-wifi41-signing-request.json.example').read_text())
    assert json.loads(installed_request.read_text()) == dict(example, owner_authorized=True, cloud_gate_comment='7493662067')
print('PASS reviewed workflow, request and Bash syntax')

with tempfile.TemporaryDirectory() as tmp:
    p = Path(tmp)
    (p/'.github').mkdir()
    request_path = p/'.github/convoy-wifi41-signing-request.json'
    request_example = json.loads((repo/'docs/delivery/convoy-wifi41-signing-request.json.example').read_text())
    owner_line = f'CM41-SIGNED-CLOUD-01 APPROVO +41 CON CANCELLAZIONE POSTHOG PENDING {source}'
    gh_data = {
        f'repos/{full_repo}/issues/comments/123': dict(issue_url=f'https://api.github.com/repos/{full_repo}/issues/10', user={'login':'Arduino89'}, body=owner_line, performed_via_github_app=None),
        f'repos/{full_repo}/actions/runs/47867389880': dict(run_attempt=1, head_sha=source, head_branch=branch, conclusion='success', path='.github/workflows/android-debug.yml'),
        f'repos/{full_repo}/actions/runs/47867389880/attempts/1/jobs': {'jobs':[dict(id=146797294532, name='build',conclusion='success', steps=[dict(name=n,status='completed',conclusion='success') for n in ('Test','Analyze','Build Android candidate','Test native Wi-Fi Direct session guards','Verify APK identity, signature and compatibility','Exercise Wi-Fi LAB and Outdoor on API 35','Exercise Android MethodChannel invite on API 35')])]},
    }
    gh = p/'gh'
    gh.write_text('''#!/usr/bin/env python3
import json,sys
from pathlib import Path
assert sys.argv[1] == 'api'
print(json.dumps(json.loads(Path('gh.json').read_text())[sys.argv[2]]))
''')
    gh.chmod(0o755)
    out = p/'output'
    env = dict(os.environ, GITHUB_REPOSITORY=full_repo, GITHUB_REF_NAME=branch, GITHUB_OUTPUT=str(out), PATH=f'{p}:{os.environ["PATH"]}')
    valid = dict(request_example, owner_authorized=True, cloud_gate_comment='123')
    def gate(name, expected=False, request=None, mutate=lambda _: None, environment=env):
        out.write_text('')
        fixture = copy.deepcopy(gh_data)
        mutate(list(fixture.values()))
        request_path.write_text(json.dumps(valid if request is None else request))
        (p/'gh.json').write_text(json.dumps(fixture))
        r = sp.run(['bash', str(repo/'tools/wifi41_delivery_gate.sh')], cwd=p, env=environment, capture_output=True, text=True)
        assert (r.returncode==0) == expected, (name,r.stderr,r.stdout)
        assert (f'source={source}\n' in out.read_text()) == expected
        print('PASS gate:', name)
    gate('complete CI and exact manual owner approval', True)
    gate('inert request',request=request_example)
    gate('other source', request=dict(valid,source_sha='a'*40))
    gate('old exception', request=dict(valid,cloud_mode='pending-owner-exception-40'))
    gate('other author',mutate=lambda f:f[0]['user'].update(login='other'))
    gate('app-created comment',mutate=lambda f:f[0].update(performed_via_github_app={'id':1}))
    gate('different PR',mutate=lambda f:f[0].update(issue_url=f'https://api.github.com/repos/{full_repo}/issues/11'))
    gate('inexact approval',mutate=lambda f:f[0].update(body=owner_line+' extra'))
    gate('wrong CI SHA',mutate=lambda f:f[1].update(head_sha='a'*40))
    gate('wrong CI attempt',mutate=lambda f:f[1].update(run_attempt=2))
    gate('missing smoke',mutate=lambda f:f[2]['jobs'][0]['steps'].pop())
    gate('different job',mutate=lambda f:f[2]['jobs'][0].update(id=7))
    gate('other branch',environment=dict(env,GITHUB_REF_NAME='main'))

print('PASS 13 GitHub fixture cases; no real calls')

# The same exact cache entries must pass the provenance check before any
# restore, and both restores must report an exact hit before private build.
steps = job['steps']
cache_check = next(s for s in steps if s.get('name') == 'Require the reviewed Gradle cache entries')
hit_check = next(s for s in steps if s.get('name') == 'Require both exact Gradle cache hits')
restore = [s for s in steps if 'actions/cache/' in s.get('uses', '')]
assert [s['id'] for s in restore] == ['gradle-cache', 'gradle-wrapper-cache']
expected_caches = (
    ('GRADLE_CACHE_KEY', '/home/runner/.gradle/caches', 11723945211),
    ('GRADLE_WRAPPER_CACHE_KEY', '/home/runner/.gradle/wrapper', 10891421612),
)
known_entries = []
for step, (key_var, path, cache_id) in zip(restore, expected_caches):
    assert step['uses'] == 'actions/cache/restore@668228422ae6a00e4ad889ee87cd7109ec5666a7'
    assert step['with'] == {
        'path': path, 'key': '${{ env.' + key_var + ' }}', 'fail-on-cache-miss': 'true',
    }
    known_entries.append(dict(
        key=job['env'][key_var], ref=f'refs/heads/{branch}', id=cache_id,
        version=sha256(f'{path}|zstd-without-long|1.0'.encode()).hexdigest(),
        size_in_bytes=1,
    ))
private_build = next(s for s in steps if s.get('name', '').startswith('Build the private'))
assert steps.index(cache_check) < steps.index(restore[0]) < steps.index(restore[1]) < steps.index(hit_check) < steps.index(private_build)
assert hit_check['env'] == {
    'GRADLE_CACHE_HIT': '${{ steps.gradle-cache.outputs.cache-hit }}',
    'GRADLE_WRAPPER_CACHE_HIT': '${{ steps.gradle-wrapper-cache.outputs.cache-hit }}',
}
with tempfile.TemporaryDirectory() as tmp:
    p = Path(tmp)
    gh = p/'gh'
    gh.write_text("""#!/usr/bin/env python3
import json, sys
from pathlib import Path
assert sys.argv[1:5] == ['api', '--method', 'GET', 'repos/Arduino89/convoy-mesh/actions/caches']
assert sys.argv[5] == '-f' and sys.argv[7:] == ['--paginate']
entries = json.loads(Path('caches.json').read_text())
for entry in entries:
    if sys.argv[6] == 'key=' + entry['key']:
        print(json.dumps({'actions_caches': [entry]}))
""")
    gh.chmod(0o755)
    env = dict(os.environ, GITHUB_REPOSITORY=full_repo, GITHUB_REF=f'refs/heads/{branch}',
               PATH=f'{p}:{os.environ["PATH"]}', **{var: job['env'][var] for var, _, _ in expected_caches})
    for name, entries, expected in (
        ('both trusted entries', known_entries, True),
        ('wrapper missing', known_entries[:1], False),
        ('Gradle entry on another ref', [dict(known_entries[0], ref='refs/heads/main'), known_entries[1]], False),
        ('Gradle cache replaced', [dict(known_entries[0], id=42), known_entries[1]], False),
        ('wrapper archive version differs', [known_entries[0], dict(known_entries[1], version='other')], False),
        ('ambiguous Gradle match', [*known_entries, dict(known_entries[0], id=42, ref='refs/heads/main')], False),
    ):
        (p/'caches.json').write_text(json.dumps(entries))
        r = sp.run(['bash', '-c', cache_check['run']], cwd=p, env=env, capture_output=True, text=True)
        assert (r.returncode == 0) == expected, (name, r.stdout, r.stderr)
        if not expected:
            assert 'Reviewed Gradle cache unavailable or ambiguous:' in r.stdout
        print('PASS cache provenance fixture:', name)

for deps, wrapper in (('true', 'true'), ('false', 'true'), ('true', '')):
    env = dict(os.environ, GRADLE_CACHE_HIT=deps, GRADLE_WRAPPER_CACHE_HIT=wrapper)
    r = sp.run(['bash', '-c', hit_check['run']], env=env, capture_output=True, text=True)
    assert (r.returncode == 0) == (deps == wrapper == 'true'), (deps, wrapper, r.stdout, r.stderr)
    print('PASS cache hit fixture:', repr(deps), repr(wrapper))

ADB_FIXTURE = r'''#!/usr/bin/env python3
import os, re, sys
from pathlib import Path

args = sys.argv[1:]
cmd = ' '.join(args)
path = Path.cwd()
with (path / 'calls').open('a') as log:
    print(cmd, file=log)
case = os.environ.get('UPGRADE_FIXTURE', 'ok')
version = (path/'installed').read_text() if (path/'installed').exists() else ''
package = 'com.example.convoy_mesh.outdoor'
data_root = '/data/user/0/' + package
app_label = 'u:object_r:app_data_file:s0:c1,c2'
if args[0] in ('root','wait-for-device','logcat'):
    sys.exit(0)
if args[0] == 'install':
    wanted = Path(args[-1]).stem
    if version == '41' and wanted == '40':
        print('INSTALL_FAILED_VERSION_DOWNGRADE')
        sys.exit(1)
    (path/'installed').write_text(wanted)
    print('Success')
    sys.exit(0)
assert 'run-as' not in args and 'uninstall' not in args
assert args[0] in ('exec-out','shell'), args
if args[1] == 'getprop':
    print('35' if args[-1].endswith('.sdk') else ('0' if case == 'device' else '1'))
elif args[1:]==['id','-u']:
    print('0')
elif args[1:4] == ['pm','list','packages']:
    if case == 'dirty': print('package:'+package)
elif args[1:5] == ['cmd','package','list','packages']:
    print(f'package:{package} uid:'+('10302' if case=='uid' and version=='41' else '10301'))
elif args[1:3] == ['dumpsys','package']:
    print(f'versionCode={version} minSdk=24')
    for p in ('ACCESS_FINE_LOCATION','ACCESS_COARSE_LOCATION','BLUETOOTH_SCAN','BLUETOOTH_CONNECT','BLUETOOTH_ADVERTISE','POST_NOTIFICATIONS'):
        print(f'android.permission.{p}: granted=true')
elif args[1] == 'stat':
    if args[-1] == data_root:
        print('10301:10301')
    else:
        seeded = path/'device'/args[-1].removeprefix(data_root + '/')
        assert seeded.exists(), args
        mode = '700' if seeded.is_dir() else '600'
        if case == 'seed-mode' and seeded.name == 'FlutterSharedPreferences.xml':
            mode = '644'
        print(f'10301:10301:{mode}', end='\r\n')
elif args[1] == 'ls':
    assert args[2] == '-Zd'
    label = app_label
    if args[-1] not in (data_root, data_root+'/shared_prefs', data_root+'/files') and not (path/'relabeled').exists():
        label = 'u:object_r:app_data_file:s0'
    if case == 'seed-label' and args[-1].endswith('/FlutterSharedPreferences.xml'):
        label = 'u:object_r:app_data_file:s0:c1,c3'
    print(label, args[-1], end='\r\n')
elif args[1] == 'cat' and args[-1].startswith('/data/user/0/'):
    rel = args[-1].split(package+'/',1)[1]
    data = (path/'device'/rel).read_bytes()
    if rel.endswith('consent.json') and (case=='seed-consent' or (case=='consent' and version=='41')):
        data=data.replace(b'false',b'true')
    sys.stdout.buffer.write(data)
elif command := re.fullmatch(r"shell cat > '/data/user/0/[^/]+/([^']+)' .*", cmd):
    file = path/'device'/command[1]
    file.parent.mkdir(parents=True,exist_ok=True)
    file.write_bytes(sys.stdin.buffer.read())
elif command := re.fullmatch(r"shell mkdir -p '/data/user/0/[^/]+/([^']+)' .*", cmd):
    (path/'device'/command[1]).mkdir(parents=True, exist_ok=True)
elif args[1] == 'restorecon':
    assert args[3:] == [data_root+'/shared_prefs', data_root+'/files']
    if case == 'restorecon':
        sys.exit(1)
    if args[2] == '-DRF' and case != 'seed-no-recursion':
        (path/'relabeled').touch()
elif args[1] in ('iptables','ip6tables'):
    if args[1]=='ip6tables' and '-C' in args and case=='egress': sys.exit(1)
elif args[1:3]==['am','start']:
    log=(path/'calls').read_text()
    for binary in ('iptables','ip6tables'):
        assert f'{binary} -w -C OUTPUT -m owner --uid-owner 10301 -j REJECT' in log
elif args[1]=='pidof':
    print('123')
elif args[1:3]==['cat','/sdcard/convoy-upgrade-flag.xml']:
    print('<hierarchy><node text="Test log" bounds="[0,0][1,1]"/><node text="Apri gruppo Wi-Fi Direct con GPS"/><node text="Consenso attivo solo per la raccolta locale"/></hierarchy>')
elif args[1] in ('pm','uiautomator','input') or args[1:3]==['dumpsys','activity']:
    pass
else:
    raise SystemExit(f'Unmodeled adb call: {args}')
'''

with tempfile.TemporaryDirectory() as tmp:
    p = Path(tmp)
    adb = p/'adb'
    adb.write_text(ADB_FIXTURE)
    adb.chmod(0o755)
    (p/'sleep').write_text('#!/bin/sh\nexit 0\n')
    (p/'sleep').chmod(0o755)
    env = dict(os.environ, PATH=f'{p}:{os.environ["PATH"]}', UPGRADE_RELEASE_CANDIDATE='true', UPGRADE_RELEASE_BASELINE='true', EXPECTED_PRIVATE_DIAGNOSTICS='true', EXPECTED_WIFI_POSITION_FLAG='true')
    seed_failures = {
        'seed-no-recursion': 'expected u:object_r:app_data_file:s0:c1,c2, observed u:object_r:app_data_file:s0\n',
        'seed-label': 'observed u:object_r:app_data_file:s0:c1,c3',
        'seed-mode': 'expected 10301:10301:600, observed 10301:10301:644',
        'seed-consent': 'expected exact synthetic local consent, observed unreadable or different bytes',
        'restorecon': 'expected success, observed nonzero adb status',
    }
    for name in ('ok','device','dirty','egress','uid','consent', *seed_failures):
        scratch = p/name
        scratch.mkdir()
        r = sp.run(['bash',str(repo/'tools/android_wifi23_signed_upgrade.sh'),'40.apk','41.apk','40','41'],cwd=scratch,env=dict(env,UPGRADE_FIXTURE=name),capture_output=True,text=True)
        assert (r.returncode==0)==(name=='ok'), (name,r.stdout,r.stderr)
        calls=(scratch/'calls').read_text()
        assert 'run-as' not in calls and 'uninstall' not in calls
        if name in ('device','dirty'): assert 'install 40.apk' not in calls
        if name=='egress': assert 'install -r 41.apk' not in calls
        if name=='uid': assert 'am start' not in calls
        if name in seed_failures:
            assert seed_failures[name] in r.stderr, (name,r.stderr)
            assert 'install -r 41.apk' not in calls
        if name=='ok':
            assert 'install -r 41.apk' in calls and 'PASS:' in (scratch/'evidence/result.txt').read_text()
            assert all(calls.count(f'{cmd} -w -C')==2 for cmd in ('iptables','ip6tables'))
        print('PASS ADB fixture:',name)

# Exercise the exact signing step against fake tooling only. The fixture's
# keytool stops execution before any private signing path can be reached.
sign = next(s['run'] for s in job['steps'] if s.get('name', '').startswith('Sign with'))
with tempfile.TemporaryDirectory() as tmp:
    p = Path(tmp)
    android_tools = p/'sdk/build-tools/36.0.0'
    android_tools.mkdir(parents=True)
    commands = {
        'aapt': ('#!/bin/bash\nversion=41\nif [[ "$3" == *Beta-40.apk ]]; then version=${FIXTURE_BASE_VERSION:-40}; fi\n'
                 'printf "package: name=\047com.example.convoy_mesh.outdoor\047 versionCode=\047%s\047 versionName=\0470.7.7-outdoor\047\\n" "$version"\n'),
        'zipalign': '#!/bin/sh\nexit 0\n',
        'apksigner': '#!/bin/sh\n[ "$1" = verify ]\n',
    }
    for name, script in commands.items():
        file=android_tools/name
        file.write_text(script)
        file.chmod(0o755)
    for name, script in {
        'javac':'#!/bin/sh\nexit 0\n',
        'java':'#!/bin/bash\n[[ "$4" == *Beta-40.apk && ${FIXTURE_BAD_CERT:-false} == false ]]\n',
        'keytool':'#!/bin/sh\ntouch reached-key-check\nexit 17\n',
    }.items():
        f=p/name
        f.write_text(script)
        f.chmod(0o755)
    env=dict(os.environ,PATH=f'{p}:{os.environ["PATH"]}',RUNNER_TEMP=tmp,ANDROID_HOME=str(p/'sdk'),KEYSTORE_BASE64='YQ==',KEYSTORE_PASSWORD='fixture',PACKAGE='com.example.convoy_mesh.outdoor',EXPECTED_CERT='f'*64)
    for name, changes, reach in (
        ('valid identity reaches mocked key check', {},True),
        ('not version 40', {'FIXTURE_BASE_VERSION':'39'},False),
        ('unexpected baseline certificate', {'FIXTURE_BAD_CERT':'true'},False),
    ):
        marker=p/'reached-key-check'
        marker.unlink(missing_ok=True)
        r=sp.run(['bash','-c',sign],cwd=p,env=dict(env,**changes),capture_output=True,text=True)
        assert r.returncode != 0 and marker.exists()==reach, (name,r.stdout,r.stderr)
        print('PASS signing guard fixture:', name)

# Validate receipts up to the private checkout boundary. The checkout does not
# exist in this fixture, so no Git or Sites command can run.
with tempfile.TemporaryDirectory() as tmp:
    p = Path(tmp)
    apk = p / 'fixture.apk'
    apk.write_bytes(b'synthetic-not-an-apk')
    receipt_path = p / 'fixture.json'
    mode = 'pending-owner-exception-41'
    certificate = 'f' * 64
    receipt = dict(
        source_sha=source, signing_run='456', attempt='1', version_code=41,
        ci_run='47867389880', ci_attempt=1, upgrade_api=35,
        apk_sha256=sha256(apk.read_bytes()).hexdigest(), apk_bytes=apk.stat().st_size,
        build_type='release', abis=['arm64-v8a','armeabi-v7a','x86_64'],
        package='com.example.convoy_mesh.outdoor', certificate_sha256=certificate,
        cloud_gate_mode=mode, cloud_gate_comment='123', wifi_positions_enabled=True,
        diagnostics_cloud_available=True, legacy_cloud_configured=False, upgrade_egress_denied=True,
    )
    env = dict(os.environ, RUNNER_TEMP=tmp, SOURCE_COMMIT=source, EXPECTED_CERT=certificate,
               OUTDOOR_DELIVERY_VERSION='41', CLOUD_MODE=mode, CLOUD_COMMENT='123',
               BASE_HASH='caf3fcb62e20aa793115a0c1bca6ed85d3bd740801d9a584a85c5450b1bbe6e0',
               WIFI23_RECIPIENT_PEM='', GITHUB_RUN_ID='456', GITHUB_RUN_ATTEMPT='1')
    for name, changes, reach in (
        ('valid receipt reaches absent Sites checkout', {},True),
        ('wrong mode', {'cloud_gate_mode':'pending-owner-exception-40'},False),
        ('wrong owner comment', {'cloud_gate_comment':'221'},False),
        ('wrong certificate', {'certificate_sha256':'a'*64},False),
        ('wrong digest', {'apk_sha256':'b'*64},False),
        ('missing egress proof', {'upgrade_egress_denied':False},False),
    ):
        receipt_path.write_text(json.dumps(dict(receipt,**changes)))
        r = sp.run(['bash', str(repo/'tools/wifi39_private_delivery.sh'), 'stage', str(apk), str(receipt_path)], cwd=p, env=env, capture_output=True, text=True)
        assert r.returncode != 0 and ('convoy-wifi41-private/site' in r.stderr)==reach, (name,r.stdout,r.stderr)
        print('PASS Sites receipt fixture:',name)
