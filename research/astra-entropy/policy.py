"""Oracle for a proposed live contract and the finite membership boundary.
The inputs model an already authenticated session and GNSS acceptance, not radio.
"""
from dataclasses import dataclass
from itertools import permutations, product
from pathlib import Path
import sys
import json

if not __debug__:
    raise SystemExit('Run without -O')


@dataclass(frozen=True)
class Sample:
    boot: int
    seq: int
    t: int
    coord_t: int
    support_t: int
    key: int
    history_id: int
    rtt: int = 100
    gnss: bool = True
    motion: bool = False
    direct: bool = True


class Live:
    def __init__(self, boot=1, floor=10):
        self.boot, self.floor, self.pos, self.until = boot, floor, None, -1

    def accept(self, p, now, kind):
        if kind in ('IDLE', 'HISTORY') or p.boot != self.boot or not p.direct:
            return False
        if not (p.gnss and p.history_id >= self.floor and 0 <= p.rtt <= 5000):
            return False
        if not (0 <= p.coord_t <= p.support_t <= p.t):
            return False
        age = p.t - p.support_t + p.rtt
        if age > 30000:
            return False
        if self.pos and (p.seq <= self.pos.seq or p.support_t <= self.pos.support_t):
            return False
        if kind == 'SAME':
            if not self.pos or p.motion or (p.key, p.coord_t, p.history_id) != (
                    self.pos.key, self.pos.coord_t, self.pos.history_id):
                return False
        elif kind != 'FULL' or p.coord_t != p.support_t:
            return False
        self.pos, self.until = p, now + 30000 - age
        return True

    def visible(self, now):
        return self.pos is not None and now <= self.until


def check():
    checks = 0
    for offset in (0, 3600000, 86400000):
        v = Live()
        assert v.accept(Sample(1,1,1000,1000,1000,1,10),offset,'FULL')
        expiry = v.until
        for fields, kind in [
            ({},'IDLE'), ({},'HISTORY'), ({'gnss': False},'SAME'),
            ({'direct':False},'SAME'), ({'seq':1},'SAME'), ({'boot':2},'SAME'),
            ({'history_id':9},'SAME'), ({'history_id':11},'SAME'), ({'support_t':1000},'SAME'),
            ({'motion':True},'SAME'), ({'key':2},'SAME'), ({'rtt':5001},'SAME'),
            ({'support_t':6500},'SAME'), ({'t':36000, 'support_t':6099},'SAME')]:
            data=dict(boot=1,seq=2,t=6000,coord_t=1000,support_t=6000,key=1,history_id=10)
            assert not v.accept(Sample(**(data|fields)),offset+5000,kind)
            assert v.until == expiry
            checks += 1
        assert v.visible(offset+29900) and not v.visible(offset+29901)
        assert v.accept(Sample(1,3,41000,1000,41000,1,10),offset+40000,'SAME')
        assert v.pos.coord_t==1000 and v.pos.support_t==41000
        assert v.accept(Sample(1,4,46000,46000,46000,2,11,motion=True),offset+45000,'FULL')
        v = Live(boot=2, floor=11)
        assert not v.accept(Sample(2,5,5000,1000,5000,2,11),offset+50000,'SAME')
        assert not v.accept(Sample(1,5,51000,51000,51000,2,11),offset+50000,'FULL')
        assert not v.accept(Sample(2,1,5000,5000,5000,3,10),offset+50000,'FULL')
        assert v.accept(Sample(2,2,26000,1000,1000,3,11,rtt=5000),offset+51000,'FULL')
        assert v.visible(offset+51000) and not v.visible(offset+51001)
    return dict(rejected_updates_preserving_expiry=checks, clock_offsets=3,
                idle_replay_floor_reboot_motion_and_exact_boundaries='PASS')


def seats():
    # Honest peers. Unique non-reusable seats allocated before the split.
    # No conflict resolution, Byzantine security or availability implied.
    trials=blocked=oversub=0
    for free in range(1,6):
        for owners in product('BC',repeat=free):
            for d,e in product(range(4),repeat=2):
                wanted = dict(B=d,C=e)
                assigned = {s: [i for i,o in enumerate(owners) if o==s][:wanted[s]] for s in 'BC'}
                union = set(assigned['B']) | set(assigned['C'])
                assert len(union)==sum(map(len,assigned.values())) and len(union)<=free
                if len(union)<d+e<=free:
                    blocked+=1
                if min(free,d)+min(free,e)>free:
                    oversub+=1
                trials+=1
    # Model only validity for two valid paths, ticket cancellation and tombstone.
    n=0
    for order in permutations(('B>D','C>D','cancel B>D','exclude D')):
        events=set()
        for evt in order:
            events.add(evt)
            active=('B>D' in events and 'cancel B>D' not in events) or 'C>D' in events
            eligible=active and 'exclude D' not in events
            if 'exclude D' in events:
                assert not eligible
            elif 'C>D' in events:
                assert eligible
        assert not eligible
        n+=1
    return dict(honest_splits=trials, no_quota_overflows=oversub,
                quota_blocks_despite_room=blocked, ticket_vs_exclusion_orders=n)


dest=Path(sys.argv[1])
dest.mkdir(exist_ok=True,parents=True)
report={'live':check(),'capacity':seats()}
(dest/'policy.json').write_text(json.dumps(report,indent=2,sort_keys=True)+'\n')
print(report)
