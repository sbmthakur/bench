import re,sys,statistics as st
d=sys.argv[1]
def load(f):
    r={}
    for l in open(f):
        m=re.search(r'FLASH_ATTN_EXT\((.*?)\):\s+\d+ runs -\s+([\d.]+) us/run',l)
        if m: r[m.group(1)]=float(m.group(2))
    return r
R={v:[load(f"{d}/{v}-r{i}.txt") for i in (1,2)] for v in ('master','pr')}
keys=[k for k in R['pr'][0] if all(k in x for v in R for x in R[v])]
print("common cases:",len(keys))
rows=[]
for k in keys:
    m=st.mean(x[k] for x in R['master']); p=st.mean(x[k] for x in R['pr'])
    # noise: within-build round spread
    nm=abs(R['master'][0][k]-R['master'][1][k])/m; np_=abs(R['pr'][0][k]-R['pr'][1][k])/p
    rows.append((m/p-1,k,m,p,nm,np_))
rows.sort()
def g(k,n): return re.search(n+r'=([^,]+(?:,[^,=]+\])?)',k).group(1)
print("speedup pr vs master, sorted (|>3%| shown):")
for s,k,m,p,nm,np_ in rows:
    if abs(s)>0.03: print(f"{s*100:+6.1f}%  m={m:10.1f} p={p:10.1f} noise m{nm*100:.1f}% p{np_*100:.1f}%  hsk={g(k,'hsk')} nr23={g(k,'nr23')} kv={g(k,'kv')} nb={g(k,'nb')} K={g(k,'type_K')} V={g(k,'type_V')}")
sp=[r[0] for r in rows]; print("median",st.median(sp)*100, "n>3%",sum(s>0.03 for s in sp),"n<-3%",sum(s<-0.03 for s in sp))
print("\nall prefill cases (nb>=64):")
for s,k,m,p,nm,np_ in sorted(rows,key=lambda r:(int(g(r[1],'hsk')),g(r[1],'type_K'),int(g(r[1],'nb')))):
    if int(g(k,'nb'))>=64: print(f"{s*100:+6.1f}%  hsk={g(k,'hsk')} hsv={g(k,'hsv')} nr23={g(k,'nr23')} kv={g(k,'kv')} nb={g(k,'nb')} K={g(k,'type_K')} V={g(k,'type_V')} sinks={g(k,'sinks')} mask={g(k,'mask')}")
pr=list(R['pr'][0]); ms=set(R['master'][0])
print("\nnot reached on master:"); [print(" ",re.sub(r',(max_bias|logit|prec|permute|kv_view|v_is|n_kv|q_head|mask_h|mask_p).*','',k), R['pr'][0][k]) for k in pr if k not in ms]
