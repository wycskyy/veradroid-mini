#!/usr/bin/env python3
# extendall.py <sets-dir>: for every 4.1.15 set in <sets-dir>/<set>/uname-v, append the uname -v of every scanned kernel whose
# (config, all exported CRCs) equals that of a kernel the set already lists. Prints what it added.
import os, sys, glob, hashlib, re, collections
B = "$WORK/binder-all"; S = sys.argv[1]
key = {}
for d in glob.glob(B + "/fwscan/kindle-*/*/"):
    if not os.path.exists(d + "crcs"): continue
    bn = open(d + "banner").read()
    if "4.1.15" not in bn: continue
    uv = re.search(r"Linux version \S+ .*\) (#.*)$", bn, re.M).group(1).strip()
    key[uv] = (hashlib.md5("".join(sorted(l for l in open(d + "config") if l.startswith("CONFIG"))).encode()).hexdigest(),
               hashlib.md5("".join(sorted(l for l in open(d + "crcs") if l.strip())).encode()).hexdigest())
owner = {}
for f in sorted(glob.glob(S + "/*/uname-v")):
    for l in open(f):
        if l.strip(): owner.setdefault(l.strip(), os.path.basename(os.path.dirname(f)))
for f in sorted(glob.glob(S + "/*/uname-v")):
    s = os.path.basename(os.path.dirname(f)); have = [l.strip() for l in open(f) if l.strip()]
    ks = set(key[u] for u in have if u in key)
    add = sorted(u for u, k in key.items() if k in ks and u not in owner)
    if add:
        open(f, "a").write("\n".join(add) + "\n")
        for u in add: owner[u] = s
        print(s, "+%d" % len(add), "; ".join(add))
