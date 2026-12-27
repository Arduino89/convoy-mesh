"""Local-only fixtures exercise the real delivery gate. No APK, keys, runner or remote."""
import base64
import json
import os
from pathlib import Path
import re
import shutil
import subprocess as sp
import sys
import tempfile
import time
import unittest

import yaml

here = Path(__file__).resolve().parent
repo = here.parents[2]
sys.path.insert(0, str(repo / 'tools'))
import convoy_lean_handoff as h

job_path = '.github/workflows/convoy-beta-delivery.yml'
parent_path = '.github/convoy-beta-delivery-request.json'
head = 'e' * 40
owner = "9001"
source = 'b' * 40
cipher = b'synthetic opaque transport fixture only'
wire = lambda o: json.dumps(o, sort_keys=True).encode()

# No network fallback. Every unrecognized endpoint raises.
mock = r'''#!/usr/bin/python3
import sys,json,os,pathlib
p=pathlib.Path
args=sys.argv[1:]
if args[0]=='api':
    route=args[-1].removeprefix('repos/Arduino89/convoy-mesh/')
    if "sites-lease" in route:
        p("polled").touch()
    data=json.loads(p("api.json").read_text())[route]
    if "delivery-request.json" in route:
        sys.stdout.buffer.write(p("parent.json").read_bytes())
    else:
        print(json.dumps(data))
elif args[:3]==['run','download','800'] and args[args.index('--name')+1]=='convoy-beta53-validated-encrypted':
    d=p(args[args.index('--dir')+1]); d.mkdir(parents=True,exist_ok=True)
    (d/'signed-53-receipt.json').write_bytes(p("validated.json").read_bytes())
    (d/'Convoy-Outdoor-Beta-53.apk.cms').write_bytes(p("opaque").read_bytes())
else:
    raise SystemExit(2)
'''


def setup(parent, template):
    (parent / 'tools').mkdir()
    (parent / 'docs/delivery').mkdir(parents=True)
    (parent / '.github').mkdir()
    for path in ('tools/convoy_lean_handoff.py','tools/convoy_lean_delivery.sh',
                 'docs/delivery/convoy-transport-recipient.pem'):
        shutil.copyfile(repo / path, parent / path)
    (parent / 'gh').write_text(mock)
    (parent / 'gh').chmod(0o700)
    env = dict(PATH=f'{parent}:/usr/bin:/bin', GITHUB_ACTIONS='true',
               GITHUB_REF_NAME=h.REF, GITHUB_REPOSITORY=h.REPO, GITHUB_RUN_ID='900',
               GITHUB_RUN_ATTEMPT='1', RUNNER_TEMP=str(parent), GITHUB_OUTPUT=str(parent/'outputs'),
               CONVOY_SITES_LEASE_BUDGET='0')

    def command(*args, success=True):
        result = sp.run(args, cwd=parent, env=env, capture_output=True, timeout=20)
        if (result.returncode == 0) != success:
            raise AssertionError((args, result.stderr.decode()[-320:]))
        return result.stdout

    helper = ['bash', 'tools/convoy_lean_delivery.sh']
    c = dict(stage="candidate_tested", version_code=53, profile='private-p9-eu-330212',
             source_sha=source, payload_sha256='5'*64, candidate_run='700',
             candidate_attempt=2, apk_sha256='7'*64, ciphertext_sha256='6'*64)
    (parent/'candidate.json').write_bytes(wire(c))
    command(*helper, "prepare-delivery", "--candidate-receipt", "candidate.json",
            "--comment", owner, "--base-version", "52",
            "--base-sha256", "d"*64, "--base-bytes","999", "--base-validated-run","650",
            "--base-validated-attempt", "1", "--out", "parent.json")
    signed = (parent/'parent.json').read_bytes()
    s = h.parse(signed)
    v = dict(schema='convoy-lean-validated-receipt-v1', stage='validated_distributable',
             distributable=True, upgrade_verified=True, upgrade_api=35, upgrade_egress_denied=True,
             downgrade_rejected=True, wifi_positions_enabled=True, shared_outing_enabled=True,
             diagnostics_cloud_available=True, legacy_cloud_configured=False, build_type="release",
             abis=["arm64-v8a","armeabi-v7a","x86_64"], cloud_gate_mode="p9-eu-330212",
             cloud_gate_comment=owner, certificate_sha256=s["expected_owner_cert_sha256"],
             payload_sha256=s["expected_payload_sha256"], pre_sign_apk_sha256=s["candidate_apk_sha256"],
             recipient_certificate_sha256=s["transport_recipient_sha256"],
             signing_run="800",attempt="1",upgrade_run="800",upgrade_attempt="1",
             apk_sha256='a'*64,apk_bytes=1000,ciphertext_sha256=h.sha(cipher))
    for k in ("profile","package","source_sha","candidate_run","version_name","version_code",
              "base_version_code","base_apk_sha256","base_source"):
        v[k]=s[k]
    receipt=wire(v)
    (parent/'validated.json').write_bytes(receipt)
    (parent/'opaque').write_bytes(cipher)
    names=[step['name'] for step in template['jobs']['protected-delivery']['steps'] if 'name' in step]
    run=dict(id=800,run_attempt=1,head_branch=h.REF,head_sha=head,event="push",
             status="completed",conclusion="success",path=job_path)
    api={
        'issues/comments/'+owner:dict(issue_url="https://api.github.com/repos/"+h.REPO+"/issues/10",
            user=dict(login="Arduino89"), performed_via_github_app=None,
            body=command(*helper, "print-approval", "candidate.json").decode().strip()),
        'actions/runs/800':run, 'actions/runs/800/attempts/1':run,
        'actions/runs/800/attempts/1/jobs':{'jobs':[dict(name="protected-delivery",
            status="completed",conclusion="success",steps=[
                dict(name=n,status="completed",conclusion="success") for n in names
                if "Promote" not in n and "Classify" not in n and "fresh Android" not in n])]},
        'actions/runs/800/artifacts':{'artifacts':[dict(name='convoy-beta53-validated-encrypted',
            expired=False,size_in_bytes=999)]},
        f"contents/{parent_path}?ref={head}":True,
    }
    request=command(sys.executable,'-I','tools/convoy_lean_handoff.py','prepare','parent.json',
                    'validated.json','--reviewed-sha256',h.sha(receipt))
    (parent/h.REQUEST).write_bytes(request)
    (parent/'api.json').write_bytes(wire(api))
    return command, helper, api, v, request


class Check(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root=Path(temp.name)
        self.current=yaml.safe_load((repo/job_path).read_text())
        self.job=yaml.safe_load((here/'convoy-beta-transport.yml.example').read_text())
        self.cmd,self.tool,self.api,self.v,self.request=setup(self.root,self.current)
        self.stage=self.root/'convoy-lean-delivery'
        self.parent=(self.root/'parent.json').read_bytes()
        self.wait=dict(name=h.WAIT,status="in_progress",conclusion=None)
        self.gate_step=dict(name=h.GATE,status="completed",conclusion="success")
        self.job_data=dict(run_id=900,run_attempt=1,head_sha=head,name='private-transport',
                           status="in_progress",conclusion=None,steps=[self.gate_step,self.wait])
        self.current_run=dict(id=900,run_attempt=1,head_sha=head,status='in_progress',conclusion=None,
                              event='push',repository=dict(full_name=h.REPO),path=h.PATH,head_branch=h.REF)
        self.api.update({'actions/runs/900':self.current_run,
                  'actions/runs/900/attempts/1/jobs':dict(total_count=1,jobs=[self.job_data]),
                  f'contents/{h.REQUEST}?ref={head}':dict(encoding='base64',content=base64.b64encode(self.request).decode())})

    def gate(self,good=True):
        (self.root/'api.json').write_bytes(wire(self.api))
        self.cmd(*self.tool,'stage-transport',success=good)
        self.assertFalse((self.stage/'request.json').exists())
        self.assertFalse((self.root/'polled').exists())
        self.assertEqual((self.stage/'transport.checked.json').is_file(),good)

    def lease(self,good,**change):
        meta=dict(run='900',attempt='1',source_sha=source,version_code=53,
                  expires_at=int(time.time())+300,wrapped_token='NOT_A_CREDENTIAL')
        meta.update(change)
        self.api['contents/.github/convoy-beta-sites-lease.json?ref='+h.REF]=meta
        (self.root/'api.json').write_bytes(wire(self.api))
        self.cmd(*self.tool,'await-transport',success=good)
        self.assertEqual((self.stage/'request.json').exists(),good)

    def test_derive_from_receipts(self):
        candidate = h.parse((self.root/'candidate.json').read_bytes())
        self.assertEqual(h.parse(self.parent)['candidate_attempt'], candidate['candidate_attempt'])
        for flag, bad in [('--candidate-run', '701'), ('--candidate-attempt','1')]:
            self.cmd(*self.tool, 'prepare-delivery','--candidate-receipt','candidate.json',
                '--comment',owner,'--base-version','52','--base-sha256','d'*64,'--base-bytes','999',
                '--base-validated-run','650','--base-validated-attempt','1',flag,bad,success=False)
        # Reproduce the former manual delivery record with the same inputs.
        fields = ['--operation','deliver-sites','--comment',owner,'--version','53',
                  '--profile',candidate['profile'],'--source',source,'--payload-sha256','5'*64,
                  '--signed-apk-sha256',self.v['apk_sha256'],'--validated-run','800',
                  '--validated-attempt','1','--base-version','52','--base-sha256','d'*64,
                  '--base-bytes','999','--base-validated-run','650','--base-validated-attempt','1']
        self.cmd(*self.tool,'prepare-delivery',*fields,'--out','manual.json')
        manual = h.parse((self.root/'manual.json').read_bytes())
        request = h.parse(self.request)
        self.assertEqual(len(fields)//2,14)
        self.assertEqual({k:v for k,v in request.items() if k in manual and not k.startswith('candidate_')},
                         {k:v for k,v in manual.items() if not k.startswith('candidate_')})
        self.assertEqual({k:request[k] for k in manual if k.startswith('candidate_')},
                         {k:h.parse(self.parent)[k] for k in manual if k.startswith('candidate_')})

    def test_scoped_wait_after_approval(self):
        self.gate()
        self.assertIn('need_sign=false\nneed_upgrade=false\nneed_deliver=true',
                      (self.root/'outputs').read_text())
        self.cmd(*self.tool,'await-transport',success=False)  # missing
        for changes in [dict(attempt='2'),dict(run='999'),dict(version_code=54),
                        dict(source_sha='f'*40),dict(expires_at=0),dict(wrapped_token='')]:
            self.lease(False,**changes)
        # +52 run 52102353515/1: 715s creation to runner start. Same simulated
        # lifetime and preflight guard for both paths. No credential is issued.
        ttl=300
        self.lease(False,expires_at=int(time.time())+ttl-715)
        self.lease(True,expires_at=int(time.time())+ttl)
        self.assertEqual((self.stage/'request.json').read_bytes(),self.request)
        self.assertFalse((self.stage/'transport.checked.json').exists())
        self.cmd(*self.tool,'await-transport',success=False)

    def test_binding_and_recovery(self):
        with self.assertRaises(ValueError):
            h.handoff(self.parent,wire(self.v),'0'*64)
        for k,bad in dict(downgrade_rejected=False,upgrade_api=34,distributable=False,
                source_sha='f'*40,profile='protected',upgrade_verified=False,upgrade_egress_denied=False,
                version_code=54,stage='signed_preupgrade',package='different',base_apk_sha256='3'*64,
                cloud_gate_comment="700",candidate_run='701',pre_sign_apk_sha256='5'*64,
                payload_sha256='3'*64,certificate_sha256='7'*64).items():
            data=wire(dict(self.v,**{k:bad}))
            with self.subTest(field=k),self.assertRaises(ValueError):
                h.handoff(self.parent,data,h.sha(data))
        recovered=wire(dict(self.v,upgrade_run="801",upgrade_attempt="2"))
        r=h.handoff(self.parent,recovered,h.sha(recovered))
        self.assertEqual((r["validated_run"],r["validated_attempt"],r["operation"]),("801",2,"deliver-sites"))
        self.assertEqual(r["candidate_attempt"],2)
        self.assertEqual(h.handoff(self.parent,recovered,h.sha(recovered)),r)

    def test_wrong_operation_audience_parent_and_ciphertext(self):
        path=self.root/h.REQUEST
        for changes in [dict(operation="sign-and-upgrade"),dict(site_id="different"),
                        dict(audience="public"),dict(previous="discard"),dict(candidate_attempt=1)]:
            path.write_bytes(wire(dict(h.parse(self.request),**changes)))
            self.gate(False)
        path.write_bytes(self.request)
        (self.root/'parent.json').write_bytes(self.parent+b' ')
        self.gate(False)
        (self.root/'parent.json').write_bytes(self.parent)
        (self.root/'opaque').write_bytes(b'changed')
        self.gate(False)

    def test_old_protections_and_legacy_path(self):
        self.cmd(*self.tool,'gate-delivery',h.REQUEST,success=False)
        self.assertTrue((self.root/'polled').exists())
        (self.root/'polled').unlink()
        comment=self.api['issues/comments/'+owner]
        comment['performed_via_github_app']={'id':1}
        self.gate(False)
        comment['performed_via_github_app']=None
        self.api['actions/runs/800/artifacts']['artifacts'][0]['expired']=True
        self.gate(False)
        self.api['actions/runs/800/artifacts']['artifacts'][0]['expired']=False
        self.api['actions/runs/800/attempts/1/jobs']['jobs'][0]['steps'][0]['conclusion']='failure'
        self.gate(False)

    def test_watcher(self):
        def read():return h.readiness(self.request,'900','1',head,lambda url:wire(self.api[url]))
        self.current_run["status"]="waiting"
        self.assertIsNone(read())
        self.current_run["status"]="in_progress"
        self.job_data["status"]="queued"
        self.assertIsNone(read())
        self.job_data["status"]="in_progress"
        steps=self.job_data["steps"]
        self.job_data["steps"]=[]
        self.assertIsNone(read())
        self.job_data["steps"]=[self.gate_step]
        self.assertIsNone(read())
        self.job_data["steps"]=steps + [self.gate_step]
        with self.assertRaises(ValueError):
            read()
        self.job_data["steps"]=steps
        self.gate_step["status"]="in_progress"
        self.assertIsNone(read())
        self.gate_step["status"]="completed"
        self.assertEqual(read()["action"],"READY_FOR_LEASE")
        self.wait.update(status='completed',conclusion='success')
        self.job_data["steps"].append(dict(name=h.TRANSFER,status='in_progress'))
        self.assertEqual(read()["action"],"TRANSFER_IN_PROGRESS")
        for field,bad in dict(run_attempt=2,head_sha='f'*40,head_branch='main',path=job_path,
                              status='completed').items():
            with self.subTest(field=field), self.assertRaises(ValueError):
                h.readiness(self.request,'900','1',head,
                    lambda url:wire(dict(self.current_run,**{field:bad})))
        with self.assertRaises(ValueError):
            h.readiness(self.request+b' ','900','1',head,lambda url:wire(self.api[url]))

    def test_transport_has_no_signer_reference(self):
        for k in ('permissions','concurrency'):
            self.assertEqual(self.job[k],self.current[k])
        self.assertEqual(set(self.job['jobs']),{'private-transport'})
        job=self.job['jobs']['private-transport']
        self.assertEqual(job['environment'],'convoy-beta-signing')
        triggers=self.job.get('on',self.job.get(True))
        self.assertEqual(triggers,dict(push=dict(branches=[h.REF],paths=[h.REQUEST])))
        self.assertEqual([s['run'].split()[-1] for s in job['steps'] if 'run' in s][:-1],
                         ['stage-transport','await-transport','deliver-sites'])
        def secrets(j):return set(re.findall(r'secrets\.([A-Z0-9_]+)',json.dumps(j)))
        self.assertEqual(secrets(self.job),{'CONVOY_WIFI23_RECIPIENT_PEM'})
        self.assertEqual(len(secrets(self.current)),3)
        self.assertNotIn("KEYSTORE",str(self.job))
        self.assertNotIn("sign-candidate",str(self.job))


if __name__ == '__main__':
    unittest.main(verbosity=2)
