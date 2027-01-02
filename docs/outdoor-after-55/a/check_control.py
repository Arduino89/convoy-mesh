"""Offline contracts for the two modified control scripts, no APK, no ADB."""
from pathlib import Path
import tempfile, subprocess as sp, sys, os
op=Path(sys.argv[1]).resolve()
source=Path('.').resolve()
base='e4c0c1180edacc68e1e7bb5b409873008a500a7d'
def verify(condition):
    if not condition: raise AssertionError('contract failed')
def run(body,folder,*args):
    return sp.run(['bash','-eu','-c',body,'--',*args],cwd=folder,
                  env={'PATH':'/usr/bin:/bin'},capture_output=True,text=True)
for path in ['tools/android_wifi23_signed_upgrade.sh','tools/wifi40_release_build.sh']:
    for root in [op,source]:sp.run(['bash','-n',str(root/path)],check=True)
build=(op/'tools/wifi40_release_build.sh').read_text()
fragment=build[build.index('# Preserve old profiles'):build.index('export ORG_GRADLE_PROJECT_convoyOutdoorLab')]
verify('flutter ' not in fragment and '--dart-define=CONVOY_WIFI_DIRECT_POSITIONS=true' in build)
with tempfile.TemporaryDirectory() as folder:
    lib=Path(folder)/'lib';lib.mkdir()
    for old in (True,False):
        (lib/'main.dart').write_bytes(sp.check_output(['git','show',base+':ConvoyMeshApp/lib/main.dart']) if old
                                     else (source/'ConvoyMeshApp/lib/main.dart').read_bytes())
        result=run("flags=(shared offline)\n"+fragment+'printf "%s\\n" "${flags[@]}"',folder)
        verify(result.returncode==0 and result.stdout.splitlines()==['shared','offline']+
               (['--dart-define=CONVOY_WIFI_DIRECT_LAB_INTEGRATED=true'] if old else []))
    print('PASS control flags for delivered and current trees')
    ev=Path(folder)/'evidence';ev.mkdir()
    for root in [source,op]:
        code=(root/'tools/android_wifi23_signed_upgrade.sh').read_text()
        fragment=code[code.index('  # Through +55'):code.index("  printf '%s\\n' 'GPS_POSITION_FLAG=true'")]
        verify('adb' not in fragment)
        button='Apri gruppo Wi-Fi Direct con GPS'
        card='Diagnostica privata gruppo Wi-Fi'
        for v,label,service,ok in [(55,button,False,True),(55,card,False,False),(56,card,False,True),
                                   (56,button,False,False),(56,card+button,False,False),
                                   (56,card,True,False),(56,'Test diagnostico',False,False)]:
            (ev/'wifi-position-flag.xml').write_text(label)
            (ev/f'package-{v}.txt').write_text('WifiDirectLabService' if service else 'ConvoyForegroundService')
            check='candidate_version=$1\ndump_upgrade_ui(){ :; }\nsleep(){ :; }\n'
            result=run(check+fragment,folder,str(v))
            verify((result.returncode==0)==ok)
        print('PASS upgrade selector 7/7', 'control' if root==op else 'source')
