"""Replay the source smoke through preview with only synthetic shell doubles."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

smoke = Path('tools/android_smoke.sh').read_text()
if not __debug__:
    raise SystemExit("Assertions required")
version = next(s.split()[1] for s in Path('ConvoyMeshApp/pubspec.yaml').read_text().splitlines()
               if s.startswith('version: '))
assert version in ('0.7.7-outdoor+54', '0.7.7-outdoor+55')
# Keep the real selectors, dump reads, routing, tap, injection and Python gate.
functions = smoke[smoke.index('runtime_ready()'):smoke.index('count_matches()')]
route = smoke[smoke.index('# A diagnostic session may begin'):smoke.index('# Explicitly start an outing')]
fixes = json.loads(Path(sys.argv[1]).read_text())
assert len(fixes) == 4 and [f['data']['fresh'] for f in fixes] == [False,False,True,True]
assert all(set(f['data']) == {'fresh','gps_ready','decision','record_track',
                              'track_added','track_points_total'} for f in fixes)
original = sys.argv[2:] == ['--original']

# The fake clock starts at the preview tap. Request visibility includes the
# 1 s buffer. Only after subscription do injections feed the recorded prefix.
fake = r'''
set -Eeuo pipefail
umask 077
OUT=.
PACKAGE=com.example.convoy_mesh.outdoor
ACTIVITY=synthetic
PID=42
OUTDOOR_RELEASE_SMOKE=true
EXPECTED_SHARED_OUTING=true
EXPECTED_WIFI_POSITION_FLAG=true
EXPECTED_BUILD_COMMIT=synthetic
EXPECTED_OUTDOOR_VERSION=$2
mode=$1
elapsed=-1
sent=0
delivered=0
delay=0
if [[ $mode == late ]]; then delay=6; fi
if [[ $mode == missing ]]; then delay=1000; fi
sleep() { if ((elapsed >= 0)); then elapsed=$((elapsed+$1)); fi; }
timeout() { [[ $2 == adb ]] || exit 91; shift 2; device "$@"; }
device() {
  case "$*" in
    "shell pidof "*) echo 42 ;;
    "shell dumpsys activity services "*|"shell uiautomator dump "*|"shell input swipe "*|"shell cmd location "*|"shell input keyevent "*|"exec-out screencap -p"|"shell am start "*) : ;;
    "shell wm size") echo 'Physical size: 320x640' ;;
    "shell cat /sdcard/convoy-test-log.xml") echo "$EXPECTED_OUTDOOR_VERSION" ;;
    "shell cat /sdcard/convoy-integrated-lab.xml") echo 'Convoy Wi-Fi Direct LAB Crea gruppo Unisciti al gruppo' ;;
    "shell cat /sdcard/convoy-lab-location.xml") echo 'Impostazioni Posizione' ;;
    "shell cat /sdcard/convoy-return-outdoor.xml") echo 'Test diagnostico' ;;
    "shell cat /sdcard/convoy-ui.xml")
      enabled=true
      if [[ $name == diagnostic-disabled ]]; then enabled=false; fi
      echo "<hierarchy><node content-desc=\"$text\" package=\"$PACKAGE\" enabled=\"$enabled\" bounds=\"[51,368][151,416]\"/></hierarchy>" ;;
    "shell input tap 101 392")
      echo "$name" >> taps
      if [[ $name == start-preview ]]; then elapsed=0; fi ;;
    "shell find "*) echo "/data/user/0/$PACKAGE/files/convoy-test-synthetic.jsonl" ;;
    "shell cat /data/user/0/"*)
      if [[ $mode == switched && $sent == 4 ]]; then sed 's/"session_id":"synthetic"/"session_id":"other"/' start
      else cat start; fi
      if ((elapsed >= delay+1)); then cat request; fi
      head -n "$delivered" fixes
      echo "$sent $delivered" > observed ;;
    "emu geo fix 10.0 45.0")
      echo "$elapsed" >> injections
      sent=$((sent+1))
      if ((elapsed >= delay)) && [[ $mode != silent && ! ( $mode == drop && $sent == 1 ) ]]; then
        delivered=$((delivered+1))
      fi
      echo OK ;;
    *) exit 92 ;;
  esac
}
'''

def row(category, event, data):
    return {'category':category,'event':event,'data':data}


def run(mode, valid):
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        def save(file, rows, offset):
            (work/file).write_text(''.join(json.dumps(dict(r,session_id='synthetic',event_index=n),
                separators=(',',':'))+'\n' for n,r in enumerate(rows,offset)))
        save('start', [row('session','start',dict(build_commit='synthetic',app_version=version)),
                       row('runtime','snapshot',dict(outing_active=False,foreground_service=False,
                                                     local_trail_points=0))], 0)
        requests = [row('gps','position_request',dict(record_track=mode == 'record'))]
        if mode == 'duplicate':
            requests *= 2
        if mode == 'stopped':
            requests.append(row('session','stop',{}))
        save('request', requests, 2)
        samples = json.loads(json.dumps(fixes))
        if mode == 'stale':
            for r in samples:
                r['data'].update(fresh=False,gps_ready=False,decision='stale_or_future_fix')
        if mode == 'trail':
            samples[2]['data'].update(track_added=True, track_points_total=1)
        save('fixes', samples, 3)
        p = subprocess.run(['bash','-s','--',mode,version], cwd=work, input=fake+functions+route,
                           text=True,capture_output=True,timeout=12)
        assert (work/'taps').read_text().splitlines() == ['open-test-log','open-integrated-wifi',
            'return-integrated-outdoor','open-radar','enable-nearby','return-test-log',
            'start-diagnostic','open-map','start-preview'], mode
        assert p.stdout.count('PASS: LAB') == 2
        if p.returncode != int(not valid):
            raise AssertionError((mode,p.returncode,p.stdout[-300:],p.stderr[-300:]))
        if not valid:
            if mode == 'trail':
                assert 'AssertionError' in p.stderr and 'Preview did not acquire' not in p.stderr
            elif mode in ('switched','stopped'):
                assert 'Preview diagnostic session changed or stopped' in p.stderr
            elif mode in ('duplicate','record'):
                assert 'Invalid preview request sequence' in p.stderr
            elif mode == 'missing' and not original:
                assert 'No preview position request' in p.stderr
            else:
                assert 'Preview did not acquire a real provider fix' in p.stderr, mode
        sent, seen = map(int,(work/'observed').read_text().split())
        injections = work/'injections'
        times = list(map(int,injections.read_text().split())) if injections.exists() else []
        if mode in ('missing','record','duplicate','stopped') and not original:
            assert not times
        else:
            assert sent == len(times) == 4 and all(b-a == 5 for a,b in zip(times,times[1:]))
        if mode == 'late':
            assert seen == (2 if original else 4)
            assert times[0] == (0 if original else 7)
        if mode == 'drop':
            assert seen == 3
        print(mode,'injections',times,'callbacks',seen,'exit',p.returncode)

for case in ('normal','late','drop','missing','silent','stale','trail'):
    run(case, case in ('normal','drop') or case == 'late' and not original)
if not original:
    for case in ('record','duplicate','stopped','switched'):
        run(case, False)
