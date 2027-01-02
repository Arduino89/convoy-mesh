"""Verify the Outdoor source history, from any repo containing the fetched objects.
Optional argument is the historical B3 ARM64 app.so from a/aot.sh.
"""
import subprocess as sp
import sys
from pathlib import Path

def git(*args):
    return sp.check_output(['git', *args], text=True).strip()

def need(value, message):
    if not value:
        raise SystemExit('Mismatch: '+message)

source = 'e4c0c1180edacc68e1e7bb5b409873008a500a7d'
a = 'd7aefab081e1ec225068091a4adad2163f82298f'
b1 = 'bb5fb09d8230fcd8e393830900fc1a5f47334b7b'
b2 = '87ff722f3031da770e4f86069b722cc02e4a30a5'
b3 = 'be266cc32d920e586efa0e5477b1a44b0530f6cd'
correction = 'c50fb625abb7c25a83e3a329372c20ca170a6b0a'
expiry = '965a058f609c9519c81311ba188a5915076ef333'
app = 'ConvoyMeshApp'
k = 'android/app/src/main/kotlin/com/example/convoy_mesh/'
j = k.replace('src/main', 'src/test')
parent = source
need(git('rev-parse',source+':'+app)=='6b9cd5a5c96e64719b1081484f7f7578126db375', 'delivered +55 tree')
for commit, tree, subtree in [
    ('2a36938527f50eb472b7f7cb2481da97bfd88546', '28593cd8c1645e9342bfd9b54662369e1e5f6f11', '20e9fe5db21b0e974525f851d61e6ae53c6738f2'),
    (a, '1c3aacd461d676564bd1256a26386097996254e6', '75ac1b63e3c9a6f3586e280347aded335ad96c58'),
    (b1, '521bcbea9d38dae157b26025d998e2a291ae4b37', '43ca5f93b58e5d63a824f9650ab65b20b18a7de1'),
    (b2, 'ddce81468542c81985ce787bc982d435aff2b8ae', '88174380f3c06aae6fc1e216ebb814f08410476d'),
    (b3, 'd2f0928f49dfee66c20e1e45c317fa3ed4de6c7f', '908c27ebd806111d0a217a78efbaf126be1613e3'),
    (correction, '54dd46e6947cfb9d9d956cbaacac2a54df825563', 'c808d6642b697e8163e98441701337695a1fa666'),
    (expiry, '94c6c46a3561fd4706a8d59f281161124e8cf1c3', '64612380dee5221885839559dc075b64ead91068'),
]:
    need(git('show','-s','--format=%P',commit)==parent,commit+' parent')
    need(git('rev-parse',commit+'^{tree}')==tree,commit+' tree')
    need(git('rev-parse',commit+':'+app)==subtree,commit+' app')
    parent=commit
print('PASS delivered +55 -> A -> TCP -> B1 -> B2 -> B3 -> B2 correction -> silent expiry, parents, full and app trees')
sp.run([sys.executable,'-IB',str(Path(__file__).parent/'a/verify.py')],check=True)
scope = [
    k+'MainActivity.kt', k+'OutdoorBasemap.kt', k+'OutdoorCompass.kt',
    j+'OutdoorBasemapTest.kt', j+'OutdoorCompassTest.kt',
    'lib/design/map/designed_map_chrome.dart','lib/design/map/trail_legend.dart',
    'lib/ledger/shared_outing_controller.dart','lib/pages/map_compass.dart',
    'lib/pages/map_page.dart','lib/pages/online_basemap.dart',
    'test/map_compass_test.dart','test/map_privacy_test.dart',
    'test/outdoor_residual_regression_test.dart','test/shared_trail_map_test.dart',
]
need(set(git('diff','--name-only',a,b3).splitlines())=={app+'/'+f for f in scope},'B scope')
def read(commit, f):
    return git('show', commit+':'+app+'/'+f)
path = 'lib/ledger/shared_outing_controller.dart'
old, new = read(source,path), read(b3,path)
start, end = new.index('\n  /// Invalidates a local map choice'), new.index('  bool owns(String author)')
need(new[:start]+new[end:]==old, 'controller outside scope predicate')
for f in ['pubspec.yaml','pubspec.lock','lib/ledger/shared_outing_panel.dart',
          'lib/design/shared_group.dart','lib/services/beta_diagnostics.dart',
          'lib/services/convoy_mesh_service.dart',k+'SharedOutingBridge.kt',
          k+'ConvoyForegroundService.kt']:
    need(read(b3,f)==read(source,f),f)
need('isDotted: !own' in read(source,'lib/pages/map_page.dart'),'old style')
need('isDotted: !own' not in read(b1,'lib/pages/map_page.dart'),'new style')
need(not git('diff','--name-only',source,b3,'--','.github'),'workflow changes')
print('PASS B scope, only a new local scope predicate in the controller, preserved group controls, bridge, service, versions, workflow files')
delta = {
    'lib/design/map/designed_map_chrome.dart',
    'lib/pages/map_page.dart', 'lib/pages/online_basemap.dart',
    'test/map_privacy_test.dart', 'test/map_compass_test.dart',
    'test/shared_outing_controller_test.dart',
}
need(set(git('diff','--name-only',b3,correction).splitlines()) ==
     {app+'/'+f for f in delta}, 'B2 correction scope')
sp.run(['git','diff','--check',b3,correction],check=True)
print('PASS B2 correction, only three map files and three tests. Android, P9 controller, compass, BLE, home, permissions, versions and workflows unchanged.')
print(git('diff','--numstat',b3,correction))
expiry_scope = {
    'lib/ledger/shared_outing_controller.dart', 'lib/pages/map_page.dart',
    'lib/pages/online_basemap.dart', 'test/map_decode_test.dart',
    'test/map_privacy_test.dart', 'test/shared_outing_controller_test.dart',
}
need(set(git('diff','--name-only',correction,expiry).splitlines()) ==
     {app+'/'+f for f in expiry_scope}, 'B2 expiry scope')
sp.run(['git','diff','--check',correction,expiry],check=True)
print('PASS silent expiry, only controller, map, tile provider and three tests. Android, home, BLE, compass, UI controls, diagnostic code, permissions, versions and workflows unchanged.')
print(git('diff','--numstat',correction,expiry))
if len(sys.argv)>1:
    data=Path(sys.argv[1]).read_bytes()
    def found(key):
        return key.encode() in data or key.encode('utf-16le') in data
    for key in ['convoy_mesh/map_compass','convoy_mesh/outdoor_basemap','Segui orientamento','Nord in alto','Cartografia online','Tracce Wi-Fi per autore','p1Arm','startSharedOutingRadio']:
        need(found(key),key)
    for key in ['startBackgroundLab','enableLabLocation','advertiseConvoyName','Wi-Fi Direct LAB','convoy_mesh/wifi_basemap','https://tile.openstreetmap.org/{z}/{x}/{y}.png']:
        need(not found(key),key)
    print('PASS selected AOT markers for ordinary P9, map and compass. Retired entries and direct tile template absent.')
