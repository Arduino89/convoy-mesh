from pathlib import Path
import xml.etree.ElementTree as ET
import hashlib, json, os, re, subprocess, zipfile
base=Path('/workspace/convoy-setup-receipt')
actual=Path(os.environ['CONVOY_APP'])
logs=Path('/workspace/.convoy-env/logs')
receipt=json.loads((base/'checks.json').read_text())
ref=receipt['source']
with zipfile.ZipFile('/workspace/Convoy-Mesh-Setup.zip') as z:
    for m in z.namelist():
        if not m.endswith('/'): assert z.read(m)==(base/Path(m).name).read_bytes()
    print('zip',len(z.namelist()))
verified=0
for row in subprocess.check_output(['git','--git-dir=upstream.git','ls-tree','-rz',ref,'--','README.md','CONTINUITY.md','.github/workflows/convoy-beta-candidate.yml','.github/workflows/android-debug.yml','ConvoyMeshApp']).split(b'\0'):
    if not row: continue
    info,p=row.split(b'\t',1)
    data=(actual.parent/p.decode()).read_bytes()
    assert hashlib.sha1(f'blob {len(data)}\0'.encode()+data).hexdigest()==info.split()[2].decode(),p
    verified+=1
print('verified blobs',verified)
assert verified==201
assert hashlib.sha256((actual/'pubspec.lock').read_bytes()).hexdigest()==receipt['pubspec_lock_sha256']
assert (logs/'test-flutter.txt').read_text().strip().splitlines()[-1]==receipt['flutter_test_result']
print(receipt['flutter_test_result'])
for label in ['error','warning','info']:
    n=len(re.findall(r'^\s*'+label+r' •',(logs/'analyze.txt').read_text(),flags=re.M))
    assert n==receipt['analyzer'][label]
    print(label,n)
for name,lines in receipt['gradle'].items():
    assert all(l in (logs/(name+'.txt')).read_text().splitlines() for l in lines)
    print(name,lines[:2])
xmls=[ET.parse(f).getroot() for f in (actual/'build/app/test-results/testDebugUnitTest').glob('TEST*.xml')]
observed={x.attrib['name']:x for x in xmls}
expected=receipt['offline_rerun']
assert len(xmls)==len(observed)==len(expected['xml_suites'])==8
for entry in expected['xml_suites']:
    x=observed[entry['name']]
    assert all(x.attrib[k]==v for k,v in entry.items())
    assert len(x.findall('testcase'))==int(x.attrib['tests'])
for name,n in expected['total'].items(): assert sum(int(x.attrib[name]) for x in xmls)==n
print("xml",len(xmls),expected['total'])
for log in ['warm','install-2']: assert f'Verified PR #10 {ref} 201 tracked files' in (logs/(log+'.txt')).read_text()
assert (logs/'tools-before.txt').read_bytes()==(logs/'tools-after.txt').read_bytes()
assert receipt['warm_setup'] in (logs/'elapsed.txt').read_text()
print("warm",receipt['warm_setup'])
assert not list(actual.rglob('*.apk'))+list(actual.rglob('*.aab'))
print("apk,aab",0,0)
