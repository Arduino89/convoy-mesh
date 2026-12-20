"""Astra, synthetic fixtures only. Original code loaded from the checked release."""
from dataclasses import replace
from math import ceil, comb, log2
from pathlib import Path
import csv
import json
import random
import struct
import sys
from cryptography.exceptions import InvalidSignature
from replay import verify

if not __debug__:
    raise SystemExit('Run without -O')
src = Path(sys.argv[1]).resolve()
verify(src)
sys.path.insert(0, str(src / 'v1/benchmark'))
import codecs_point_and_batch as g
from scenarios import build_standard_scenarios

out = Path(sys.argv[2])
out.mkdir(exist_ok=True, parents=True)
ctx = g.CryptoContext()
sc = {s.name: s for s in build_standard_scenarios()}
def cols(p):
    return p.point_id, p.segment, p.time_ms, p.lat_e7, p.lon_e7, p.accuracy_dm

def pages(pts, size=32):
    return [pts[i:i+size] for i in range(0, len(pts), size)]

def emit(name, rows):
    with (out / (name + '.csv')).open('w', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=rows[0], lineterminator='\n')
        writer.writeheader()
        writer.writerows(rows)

def zig(x):
    return 2*abs(x) - int(x < 0)

def cost(rs, bits):
    # Independent exhaustive accounting, including unary stop and escape.
    zz = [zig(x) for x in rs]
    def trial(k):
        return bits + sum((z >> k)+1+k if (z >> k)<24 else
                          25+6+max(1,z.bit_length()) for z in zz)
    return min(map(trial, range(1 << bits)))

def rice(pts, predict=True):
    diffs = [[] for _ in range(6)]
    for i, p in enumerate(pts[1:], 1):
        a = cols(pts[i-1])
        la, lo = a[3:5]
        if predict:
            prev = cols(pts[i-2])[2:] if i>1 and pts[i-2].segment==a[1] else None
            la, lo = g.causal_predict_latlon(a[2:], prev, p.time_ms, p.segment==a[1], 1e7/111195.)
        for k, (v, base) in enumerate(zip(cols(p),(a[0]+1,a[1],a[2]+5000,la,lo,a[5]))):
            diffs[k].append(v-base)
    bits = 143 + sum(cost(rs,k) for j,(rs,k) in enumerate(zip(diffs,[4,4,4,5,5,4]))
                     if j>=2 or any(rs))
    return ceil(bits/8)

def encoded(pts):
    wire, decoded, _ = g.encode_decode_c7_cmp10_lossless(ctx, pts)
    assert list(map(cols,decoded)) == list(map(cols,pts))
    assert not any(p.is_estimated for p in decoded)
    assert len(wire) == 102 + rice(pts)
    return len(wire)

def check_rice():
    rng = random.Random(901)
    trials = 0
    for b in (3,4,5):
        for size in (1,2,7,31):
            for amp in (0,1,7,12,24,80,500,2**32):
                for _ in range(10):
                    r = [rng.randint(-amp,amp) for _ in range(size)]
                    w = g.BitWriter()
                    g.write_rice_block(w,r,b)
                    assert w.total_bits == cost(r,b)
                    assert g.read_rice_block(g.BitReader(w.to_bytes()),size,b)==r
                    trials+=1
    return trials

def check_merkle():
    # Functional compatibility test of the two published helpers.
    successes, failed, lengths = 0,0,[]
    for n in range(1,33):
        leaves = [struct.pack('>I', i) for i in range(n)]
        root, salts, levels = g.build_salted_merkle_tree(leaves,bytes(range(32)))
        for start in range(n):
            proof = g.merkle_suffix_multiproof(levels,start)
            rebuilt = g.verify_merkle_suffix(leaves[start:],salts[start:],start,n,proof)
            if root == rebuilt:
                successes += 1
            else:
                failed += 1
            assert (root==rebuilt) == (n & (n-1) == 0)
            if n==32:
                assert len(proof)==start.bit_count()
                lengths.append(16*(32-start)+32*len(proof))
                assert g.verify_merkle_suffix([b'changed']+leaves[start+1:],salts[start:],start,n,proof)!=root
    return dict(valid=successes,inconsistent_padding=failed,altered_rejected=32,
                max_suffix_material_32=max(lengths[1:]),floor_251_suffix_material=lengths[26])

def boundaries():
    a = sc['walking'].track_points[0]
    results = {}
    for field,v in [('point_id',65536),('segment',256),('time_ms',2**44),('accuracy_dm',1024)]:
        try:
            encoded([replace(a,**{field:v})])
        except (struct.error,AssertionError) as e:
            results[field]=[v,type(e).__name__]
        else:
            raise AssertionError(field)
    # No timestamp rounding may renew validity at a threshold.
    assert 15001 > 15000 >= round(15001/100)*100
    # Valid signed block, verify ordinary signature mismatch on a different application scope.
    pts=sc['walking'].track_points[:5]
    wire,_,_=g.encode_decode_c7_cmp10_lossless(ctx,pts)
    count, salt, signature, _ = g._open_merkle_wire(ctx,wire,ctx._nonce_ctr)
    leaves = [g._canonical_leaf(*cols(p)) for p in pts]
    assert count==len(pts)
    g._verify_merkle_leaves(ctx,leaves,salt,signature)
    original=ctx.scope_bytes
    try:
        ctx.scope_bytes=bytes([original[0]^1])+original[1:]
        g._verify_merkle_leaves(ctx,leaves,salt,signature)
        raise AssertionError('scope')
    except InvalidSignature:
        results['foreign_scope']='rejected'
    finally:
        ctx.scope_bytes=original
    try:
        g.read_rice_block(g.BitReader(b''),1)
        raise AssertionError('truncated')
    except EOFError:
        results['truncated']='EOF'
    return results

def compare():
    rows=[]
    for s in sc.values():
        pts=s.track_points if len(s.track_points)>=32 else s.live_ticks
        batches=pages(pts)
        sizes=[encoded(b) for b in batches]
        c6=sum(len(g.encode_decode_c6_delta1_varint_merkle(ctx,b)[0]) for b in batches)
        c8=sum(len(g.encode_decode_c7_cmp10_lossless(ctx,b,True)[0]) for b in batches)
        # Same envelope. D1 is a bit-budget, not a second production decoder.
        plain=sum(rice(b,False)+102 for b in batches)
        rows.append(dict(scenario=s.name,n=len(pts),blocks=len(batches),wire_C7=sum(sizes),
            body_C7=sum(sizes)-102*len(batches),max_block=max(sizes),over255=sum(x>255 for x in sizes),
            bpp=round(8*sum(sizes)/len(pts),4),D1_Rice_budget=plain,
            D1_LEB128_C6=c6,rANS_C8=c8,raw26_plus_envelope=26*len(pts)+102*len(batches)))
    emit('codec',rows)
    return rows

def p9_frame(clear, binary=False):
    return clear+19 if binary else 4*ceil((clear+17)/3)+1

def sync():
    # Logical, one-way pull only. Sender has all rows, receiver is a subset.
    # No reverse inventory, radio/handshake or allocation of slots.
    rows=[]
    for seed in range(20261215,20261225):
        tracks = [s.track_points for s in build_standard_scenarios(seed) if s.name=='walking'][0]
        assert len(tracks)>=512
        for case,n,total,num in [('H1',3,360,0),('H2',6,360,1080),('H3',10,512,768),
                                 ('one_each',6,360,6),('single',6,1,6)]:
            rng=random.Random(seed)
            gaps=set(rng.sample(range(total*n),num)) if case=='H3' else set()
            p9=p9bin=cnt=modified=sent=0
            c7=forward=rawsig=0
            # One map per author for scattered loss; append and unchanged have cheaper paths.
            have=21+21*n
            if case in ('one_each','H3'):
                have+=21+n*(4+ceil(total/8))
            for author in range(n):
                pts=[replace(p,point_id=i+1) for i,p in enumerate(tracks[:total])]
                missing=([i for i in range(total) if i+total*author in gaps] if case=='H3'
                         else [rng.randrange(total)] if case=='one_each'
                         else list(range(total-num//n,total)))
                needed=set(missing)
                for i,b in enumerate(pages(pts)):
                    k=sum(i*32+j in needed for j in range(len(b)))
                    sizes=[74,1]
                    if k:
                        # inventory, WANT, DATA (nominal 71 B DER), ACK
                        sizes.extend((34+36*len(b),34+36*k,34+115*k,3))
                        modified+=1
                        forward+=encoded(b)
                    p9+=sum(p9_frame(s) for s in sizes)
                    p9bin+=sum(p9_frame(s,True) for s in sizes)
                    cnt+=1
                for b in pages([pts[i] for i in missing]):
                    c7+=encoded(b)
                    rawsig+=53+115*len(b)
                    sent+=1
            assert (num==0)==(modified==0)
            author_ctrl=have+(23*ceil(sent/8) if sent else 21)
            relay_ctrl=have+(23*ceil(modified/8) if modified else 21)
            rows.append(dict(seed=seed,case=case,missing=num,pages=cnt,dirty=modified,P9=p9,
                        P9_bin=p9bin,P9_records_optimistic_vector=rawsig+author_ctrl,
                        orig_blocks_C7=forward,authored_blocks_C7=c7,author_ctrl=author_ctrl,
                        forward_C7_total=forward+relay_ctrl,author_C7_total=c7+author_ctrl,
                        forward_saved_pct=round(100*(1-(forward+relay_ctrl)/p9),3),
                        author_saved_pct=round(100*(1-(c7+author_ctrl)/p9),3)))
    emit('sync',rows)
    return rows

def uvar(n):
    assert n>=0
    data=bytearray()
    while n>=128:
        data.append((n & 127)|128)
        n >>= 7
    return bytes(data)+bytes([n])

def unpack(data, count):
    pos=0
    values=[]
    for _ in range(count):
        v=0
        for j in range(10):
            if pos>=len(data):
                raise ValueError('truncated')
            b=data[pos]
            pos+=1
            v |= (b & 127) << (7*j)
            if b<128:
                if (b==0 and j) or v>=2**64:
                    raise ValueError('noncanonical')
                break
        else:
            raise ValueError('oversize')
        values.append(v//2 if v%2==0 else -(v//2)-1)
    if pos!=len(data):
        raise ValueError('trailing')
    return values

def live():
    # Separate experiment. No production keys. Simulate one direction and
    # expand over the 4 direct + 4 wrapped crossings of a three-device star.
    rows=[]
    for name in ['walking','stationary','sharp_turns','noisy_gps','sudden_stops']:
        pts=sc[name].live_ticks
        n=len(pts)
        same=sum(p.is_stationary_support for p in pts)
        budget=n*8*24+8*(28*same+95*(n-same))+n*4*2*19
        signed=0
        prev=(0,)*7
        # Include the logical history ID and a sample sequence, not just lat/lon.
        for i,p in enumerate(pts):
            base=(0,)*7 if i%12==0 else prev
            fixed=(1000001+i,*cols(p)[1:],i+1)
            raw=struct.pack('>IIqiiHI',*fixed)
            delta=b''.join(uvar(zig(a-b)) for a,b in zip(fixed,base))
            header=struct.pack('>BIHI',1,i+1,0,base[0])
            domain=b'Astra-live-synthetic-v1'+ctx.scope_bytes+ctx.author_id+ctx.incarnation_bytes
            sig=ctx.sign_p1363(domain+raw)
            frame=ctx.seal_frame(header+delta+sig)
            check=ctx.open_frame(frame,ctx._nonce_ctr)
            tag,seq,age,bid=struct.unpack('>BIHI',check[:11])
            assert (tag,seq,age,bid)==(1,i+1,0,base[0])
            restored=tuple(x+y for x,y in zip(base,unpack(check[11:-64],7)))
            assert restored==fixed and ctx.verify_p1363(domain+struct.pack('>IIqiiHI',*restored),check[-64:])
            signed+=8*(24+len(frame)+2)+4*2*22
            prev=fixed
        # Full P9 two-direction PULSE+LIVE exchanges at representative 71-byte DER.
        p9=n*4*sum(4*ceil(s/3)+1 for s in (22,141,44,163))
        rows.append(dict(scenario=name,ticks=n,same=same,frames=16*n,P9_DER71=p9,
            Gemini_fixed19_exact_hops=budget,Gemini_saved_pct=round(100*(1-budget/p9),3),
            Astra_signed_every_support=signed,Astra_saved_pct=round(100*(1-signed/p9),3)))
    emit('live',rows)
    for malformed in (b'',bytes([128])*11,bytes([128,0]),bytes([0,1])):
        try:
            unpack(malformed,1)
        except ValueError:
            continue
        raise AssertionError('invalid residual')
    return rows

def reconciliation():
    # A contiguous prefix plus 64 tail bits need not locate arbitrary holes.
    # An additional digest detects inequality but is not a request list.
    rng=random.Random(23)
    def vector(have):
        base=max(have,default=0)-63
        first=1
        while first in have:
            first+=1
        return first-1,base,tuple(k in have for k in range(base,base+64))
    full=set(range(1,513))
    x=full-{2,79}; y=full-{2,300}
    assert vector(x)==vector(y) and full-x!=full-y
    hist=[]
    for last, gap in ((512,77),(5760,864),(1000000,150)):
        # Third case: large ID space, only 1000 actual rows before losses.
        for iteration in range(20):
            ids=set(range(1,last+1)) if last<=5760 else set(rng.sample(range(1,last+1),1000))
            floor=rng.choice([1,1,last//3])
            allowed={i for i in ids if i>=floor}
            need=set(rng.sample(sorted(allowed),gap))
            # Explicit, canonical 32-bit ID lists vs per-range bitmap vs runs.
            known=allowed-need
            mask=bytearray(ceil((last-floor+1)/8))
            for i in known:
                mask[(i-floor)//8]|=1<<((i-floor)%8)
            recovered={i for i in allowed if not mask[(i-floor)//8] & (1<<((i-floor)%8))}
            assert recovered==need
            runs=sum(i-1 not in known for i in known)
            ordered=sorted(known)
            diff=b''.join(uvar(i-j) for i,j in zip(ordered,[floor-1]+ordered))
            # Reconcile an authorized snapshot, then lose the ACK and restart.
            receive=set(known)
            batched=pages(sorted(recovered,reverse=True))
            for b in batched[::2]:
                receive.update(b)
            persisted=set(receive)
            for b in reversed(batched):
                persisted.update(b)
            assert persisted==allowed and not (persisted-ids)
            hist.append(dict(last=last,trial=iteration,first=floor,records=len(ids),lost=gap,
                         sent_ids=len(known),bitmap=len(mask),id_list=4*len(known),runs=8*runs,
                         delta_ids=len(diff),best=min(len(mask),8*runs,len(diff)),after_retry=len(persisted)))
    emit('sets',hist)
    return dict(equal_prefix_tail_different_missing=True, log2_masks_512_77=round(log2(comb(512,77)),2),
                log2_masks_448_77=round(log2(comb(448,77)),2),exact_set_trials=len(hist))

if __name__=='__main__':
    report=dict(rice_trials=check_rice(),merkle=check_merkle(),bounds=boundaries(),sets=reconciliation())
    compare()
    sync()
    live()
    (out/'checks.json').write_text(json.dumps(report,indent=2,sort_keys=True)+'\n')
    print(report)
