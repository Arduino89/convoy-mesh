"""Event and sensitivity models. No Android execution, energy or RF measurement."""
import csv
import json
from collections import Counter
from itertools import product
from math import ceil
from pathlib import Path
from random import Random
from statistics import mean
import sys

if not __debug__:
    raise SystemExit('Run without -O')
out=Path(sys.argv[1])
out.mkdir(exist_ok=True,parents=True)

def write(name,rows):
    with (out / (name+'.csv')).open('w',newline='') as f:
        w=csv.DictWriter(f, fieldnames=rows[0],lineterminator='\n')
        w.writeheader()
        w.writerows(rows)

def rendezvous(seed,mode,detect,join,loss,sync):
    # Two surviving phones. Their clocks have independent starting offsets.
    # Initial hints of roles can agree on the surviving pair, or be stale.
    def calendar(side):
        rnd=Random(10000*side+seed)
        t=rnd.randint(0,detect)
        i=0
        while t<180:
            base=2<<min(3,i)
            t+=rnd.randint(base,base+base//2)
            host=bool(rnd.getrandbits(1))
            if mode!='random' and i==0:
                host=(side==0) if mode=='pair' else True
            end=t+(32 if host else 16)
            yield (t,end,host)
            i+=1
            t=end
    left,right=list(calendar(0)),list(calendar(1))
    trials=0
    rnd=Random(20000+seed)
    for a,b,h in left:
        for c,d,k in right:
            # At least 2 s together to discover. Both stay available through
            # negotiation in this conservative window model. One trial per overlap.
            start=max(a,c)
            if h==k or min(b,d)-start < 2+join:
                continue
            trials+=1
            if rnd.random()>=loss:
                auth=start+2+join
                return min(181,auth+sync),trials,auth
    return 181,trials,181

def recovery():
    rows=[]
    for profile,detect,join,loss,sync in [('ideal',0,1,0,1),('normal',5,4,.1,1),
            ('silent',30,4,.1,1),('stress',30,10,.4,4),('denied',5,4,1,1)]:
        for mode in ('random','pair','stale'):
            sample=[rendezvous(i,mode,detect,join,loss,sync) for i in range(2000)]
            times=sorted(t if t<=180 else 181 for t,_,_ in sample)
            def percentile(p):
                t=times[ceil(len(times)*p)-1]
                return t if t!=181 else '>180'
            def pct(seconds):
                return round(100*sum(t<=seconds for t in times)/len(times),2)
            rows.append(dict(profile=profile,mode=mode,attempts=len(times),max_detect_s=detect,
                join_s=join,p_fail=loss,drain_s=sync,within6_pct=pct(6),within20_pct=pct(20),
                within120_pct=pct(120),censored=sum(t==181 for t in times),
                p50_s=percentile(.5),p95_s=percentile(.95),
                mean_opportunities=round(mean(x[1] for x in sample),3)))
    assert all(r['censored']==2000 for r in rows if r['profile']=='denied')
    write('recovery',rows)

def topology():
    # Time-expanded store and forward. One slot = 5 s; simultaneous sends read
    # only previous state. No fantasy path through a disconnected interval.
    # 96 initial and 240 new rows per author, four pages per directed link/tick.
    rows=[]
    for n in (3,4,6,10,20):
        for mode in ('static3','rotating3','chain_no_route','chain','chain_slow','chain_cut','ring'):
            allpairs=n*(n-1)
            known=[{i*1000+k for k in range(96)} for i in range(n)]
            allids=set.union(*known)
            live=Counter()
            gaps=Counter()
            latest=Counter()
            hops=0; reject=0; copies=0; deficit=None; finish=None
            for t in range(360):
                if t<240:
                    for i in range(n):
                        seq=i*1000+96+t
                        known[i].add(seq)
                        allids.add(seq)
                cut=(90<=t<126 or mode=='chain_cut' and t>=90)
                # Same physical cut in each profile except persistent negative.
                if mode in ('static3','rotating3'):
                    start=(t//12)%n if mode=='rotating3' else 0
                    order=[(start+i)%n for i in range(n)]
                    groups=[order[i:i+3] for i in range(0,n,3)]
                    edges=[(g[0],v) for g in groups for v in g[1:]]
                    if mode=='rotating3' and t%12<2:
                        edges=[]
                else:
                    edges=[(i,i+1) for i in range(n-1)]
                    if mode=='ring':
                        edges.append((n-1,0))
                edges=[(i,j) for i,j in edges if not cut or (i<n//2)==(j<n//2)]
                adj=[[] for i in range(n)]
                coming=[set() for i in range(n)]
                for u,v in edges:
                    for i,j in ((u,v),(v,u)):
                        adj[i].append(j)
                        chunk=sorted(known[i]-known[j])[:128]
                        coming[j].update(chunk)
                        copies+=len(chunk)
                for i in range(n):
                    known[i].update(coming[i])
                if t<240:
                    for i in range(n):
                        dist={i:0}
                        q=[i]
                        for u in q:
                            for v in adj[u]:
                                if v not in dist:
                                    q.append(v)
                                    dist[v]=dist[u]+1
                        for j,h in dist.items():
                            if i==j or mode=='chain_no_route' and h>1:
                                continue
                            hops+=h
                            if h*2*(180 if mode=='chain_slow' else 60)>5000:
                                reject+=1
                                continue
                            live[i,j]+=1
                            gaps[i,j]=max(gaps[i,j],t+1-latest[i,j])
                            latest[i,j]=t+1
                debt=n*len(allids)-sum(map(len,known))
                if t==239:
                    deficit=debt
                if t>=239 and debt==0 and finish is None:
                    finish=(t-239)*5
            directions=[(i,j) for i in range(n) for j in range(n) if i!=j]
            assert all(s<=allids for s in known)
            if mode=='chain_cut':
                assert debt>0
            if mode=='static3' and n>3:
                assert len(live)<allpairs
            rows.append(dict(n=n,mode=mode,directions=allpairs,never=allpairs-len(live),
                live_pct=round(100*sum(live.values())/(240*allpairs),3),
                min_pct=round(100*min(live[p] for p in directions)/240,3),
                max_gap_edges_s=5*max(max(gaps[p],240-latest[p]) for p in directions),
                rtt_rejected=reject,live_pair_hops=hops,history_transmissions=copies,
                missing_20min=deficit,missing_30min=debt,drain_s=finish))
    write('topology',rows)

def energy():
    rows=[]
    for hold,off,rec,attempts in product((37.25,61.5,110),(0,15,40),(0.85536,3.7881,7.5762),(1,2)):
        gain=(hold-off)/1000
        # rec is a scenario cost incremental over the off state.
        rows.append(dict(hold_mW=hold,off_mW=off,rejoin_J=rec,repeats=attempts,
            break_even_s=round(rec*attempts/gain,2) if gain>0 else 'never',
            saving_J_at60=round(60*gain-rec*attempts,4)))
    write('energy',rows)
    # D uses a 50/50 split of two roles. Rotate 0/1/2 times with identical work.
    rows=[]
    for penalty in (0,3.7881,7.5762):
        for changes in (0,1,2):
            go=(104*.65+92*.35+6.5)*2
            cli=(47*.65+31*.35+4.5)*2
            each=[cli+((go-cli)/(changes+1) if i<=changes else 0)+changes*penalty/3.6 for i in range(3)]
            rows.append(dict(changes=changes,penalty_J_per_node=penalty,role_mean_mWh=round(mean(each),3),
                             role_max_mWh=round(max(each),3),blackout_s_if_13_5=changes*13.5))
    write('rotation',rows)

def prior(path):
    with path.open() as f:
        records=list(csv.DictReader(f))
    assert len(records)==840 and len({(r['n'],r['profile'],r['scene'],r['seed']) for r in records})==840
    rows=[]
    for n,prof in product((3,4,6,10,20),sorted({r['profile'] for r in records})):
        selected=[r for r in records if int(r['n'])==n and r['profile']==prof]
        assert len(selected)==12
        rows.append(dict(n=n,profile=prof,runs=len(selected),
            worst_direction_min_pct=min(float(r['worst']) for r in selected),
            never_sum=sum(int(r['never']) for r in selected),
            max_missing60=max(int(r['missing60']) for r in selected)))
    write('prior',rows)

if __name__=='__main__':
    recovery()
    topology()
    energy()
    prior(Path(sys.argv[2]))
