"""Run in the Git repository with the three full objects, plus two optional AOT outputs."""
from pathlib import Path
import subprocess as sp,sys
src='e4c0c1180edacc68e1e7bb5b409873008a500a7d'
a='2a36938527f50eb472b7f7cb2481da97bfd88546'
dest='d7aefab081e1ec225068091a4adad2163f82298f'
app='ConvoyMeshApp'
k=app+'/android/app/src/main/kotlin/com/example/convoy_mesh/'
def git(*args):return sp.check_output(['git',*args]).decode().strip()
def need(x):
    if not x: raise SystemExit('Mismatch')
def file(ref,f):return git('show',ref+':'+f)
need(git('rev-parse',a+'^')==src and git('rev-parse',dest+'^')==a)
need(git('rev-parse',a+'^{tree}')=='28593cd8c1645e9342bfd9b54662369e1e5f6f11')
need(git('rev-parse',dest+'^{tree}')=='1c3aacd461d676564bd1256a26386097996254e6')
need(git('diff','--name-only',a,dest)==app+'/test/shared_outing_tcp_test.dart')
old=file(src,app+'/test/wifi_direct_offline_lab_test.dart').splitlines()
new=file(dest,app+'/test/shared_outing_tcp_test.dart')
for section in (old[565:641],old[1208:1221]):need('\n'.join(section) in new)
for path in ['pubspec.yaml','pubspec.lock','lib/ledger/shared_outing_panel.dart','lib/ledger/shared_outing_controller.dart',
             'lib/services/beta_diagnostics.dart','lib/ble','lib/design','test/outdoor_home_test.dart']:
    need(not git('diff','--name-only',src,dest,'--',app+'/'+path))
need(not git('diff','--name-only',src,dest,'--',k+'SharedOuting*.kt',k+'WifiDirectCleanup.kt',k+'ConvoyForegroundService.kt'))
for f,start,end in [('ConvoyWifiDirectLabAdapter.kt','    private fun releaseP2p(','\n    }\n'),
                    ('WifiDirectGroupKey.kt','internal class WifiDirectGroupKey','\n}')]:
    def part(ref):
        s=file(ref,k+f); b=s.index(start)
        return s[b:s.index(end,b)]
    need(part(src)==part(dest))
print('PASS parents, trees, retained TCP checks, chooser/controller, shared native core, releaseP2p, P9, BLE, design and package')
if len(sys.argv)>1:
    before,after=(Path(d,'arm64-v8a/app.so').read_bytes() for d in sys.argv[1:])
    def found(s,b):return s.encode() in b or s.encode('utf-16le') in b
    for s in ['startBackgroundLab','enableLabLocation','advertiseConvoyName','Wi-Fi Direct LAB','Apri gruppo Wi-Fi Direct con GPS']:
        need(found(s,before) and not found(s,after))
    for s in ['p1Arm','startSharedOutingRadio','openSharedInvite','requestRequiredPermission','Avvia uscita Outdoor','Richiedi ingresso','Diagnostica privata gruppo Wi-Fi']:
        need(found(s,before) and found(s,after))
    print('PASS AOT selected markers. Before/after/delta',len(before),len(after),len(after)-len(before))
