#!/usr/bin/env python3
# group41.py: every scanned 4.1.15 kernel -> (config md5, all-CRC hash) group, and which shipped set (uname-v) covers it
import os, glob, hashlib, re, collections
B = "$WORK/binder-all"
sets = {}
for f in glob.glob(B + "/veradroid-pw6/kmod/4.1.15-lab126/*/uname-v"):
    for l in open(f):
        if l.strip(): sets[l.strip()] = os.path.basename(os.path.dirname(f))
rows = []
for d in sorted(glob.glob(B + "/fwscan/kindle-*/*/")):
    bn = open(d + "banner").read() if os.path.exists(d + "banner") else ""
    if "4.1.15" not in bn: continue
    m = re.search(r"Linux version \S+ .*\) (#.*)$", bn, re.M); uv = m.group(1).strip() if m else "?"
    cfg = hashlib.md5("".join(sorted(l for l in open(d + "config") if l.startswith("CONFIG"))).encode()).hexdigest()[:8]
    crc = hashlib.md5("".join(sorted(l for l in open(d + "crcs") if l.strip())).encode()).hexdigest()[:8] if os.path.exists(d + "crcs") else "-"
    p = d.rstrip("/").split("/"); rows.append((p[-2], p[-1], uv, cfg, crc, sets.get(uv, "")))
groups = collections.defaultdict(list)
for r in rows: groups[(r[3], r[4])].append(r)
for k, rs in sorted(groups.items(), key=lambda kv: kv[1][0][0] + kv[1][0][1]):
    covered = sorted(set(r[5] for r in rs if r[5]))
    print("GROUP cfg=%s crc=%s sets=%s" % (k[0], k[1], ",".join(covered) or "NONE"))
    for r in rs: print("   %-20s %-11s %-45s %s" % (r[0], r[1], r[2], r[5] or "-"))
