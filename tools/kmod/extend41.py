#!/usr/bin/env python3
# extend41.py <out-dir>: shipped 4.1.15 sets + every scanned kernel whose (config, all exported CRCs) equals a kernel the set
# already lists -> <out>/<set>/{binder.ko,uinput.ko,uname-v} with the new uname-v lines appended (modules copied unchanged)
import os, glob, hashlib, re, collections, shutil, sys
B = "$WORK/binder-all"; OUT = sys.argv[1]
sets = {}; setfiles = {}
for f in glob.glob(B + "/veradroid-pw6/kmod/4.1.15-lab126/*/uname-v"):
    s = os.path.basename(os.path.dirname(f)); setfiles[s] = [l.rstrip("\n") for l in open(f) if l.strip()]
    for l in setfiles[s]: sets[l] = s
key = {}; byuv = {}
for d in sorted(glob.glob(B + "/fwscan/kindle-*/*/")):
    bn = open(d + "banner").read() if os.path.exists(d + "banner") else ""
    if "4.1.15" not in bn or not os.path.exists(d + "crcs"): continue
    uv = re.search(r"Linux version \S+ .*\) (#.*)$", bn, re.M).group(1).strip()
    k = (hashlib.md5("".join(sorted(l for l in open(d + "config") if l.startswith("CONFIG"))).encode()).hexdigest(),
         hashlib.md5("".join(sorted(l for l in open(d + "crcs") if l.strip())).encode()).hexdigest())
    key[uv] = k; byuv[uv] = d
add = collections.defaultdict(list)
for uv, k in key.items():
    if uv in sets: continue
    hits = sorted(set(sets[u] for u, kk in key.items() if kk == k and u in sets))
    if len(hits) >= 1: add[hits[0]].append((uv, byuv[uv]))   # equal kernels: any of the matching sets works; take the first
for s, items in sorted(add.items()):
    o = os.path.join(OUT, s); os.makedirs(o, exist_ok=True)
    src = os.path.join(B, "veradroid-pw6/kmod/4.1.15-lab126", s)
    for f in ("binder.ko", "uinput.ko"): shutil.copy2(os.path.join(src, f), o)
    lines = setfiles[s] + sorted(uv for uv, _ in items)
    open(os.path.join(o, "uname-v"), "w").write("\n".join(lines) + "\n")
    print(s, "+%d" % len(items), "; ".join("%s %s" % (d.rstrip("/").split("/")[-2][7:], d.rstrip("/").split("/")[-1]) for _, d in sorted(items, key=lambda x: x[1])))
