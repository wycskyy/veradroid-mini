#!/usr/bin/env python3
# assemble41.py <out> <name>=<model>/<version> ...: new 4.1.15 sets (build-fw.sh output in kmod-pkg) + every scanned kernel
# whose (config, all exported CRCs) equals the one the set was built against -> <out>/<name>/{binder.ko,uinput.ko,uname-v}
import os, sys, glob, hashlib, re, shutil
B = "$WORK/binder-all"; OUT = sys.argv[1]
def key(d):
    return (hashlib.md5("".join(sorted(l for l in open(d + "/config") if l.startswith("CONFIG"))).encode()).hexdigest(),
            hashlib.md5("".join(sorted(l for l in open(d + "/crcs") if l.strip())).encode()).hexdigest())
def uv(d):
    return re.search(r"Linux version \S+ .*\) (#.*)$", open(d + "/banner").read(), re.M).group(1).strip()
scan = [d.rstrip("/") for d in glob.glob(B + "/fwscan/kindle-*/*/") if os.path.exists(d + "crcs") and "4.1.15" in open(d + "banner").read()]
for a in sys.argv[2:]:
    name, rep = a.split("="); rd = B + "/fwscan/kindle-" + rep
    k = key(rd); members = sorted(set(uv(d) for d in scan if key(d) == k))
    src = B + "/kmod-pkg/4.1.15-lab126/" + name; o = os.path.join(OUT, name); os.makedirs(o, exist_ok=True)
    built = open(src + "/uname-v").read().strip()
    assert built in members, (name, built)
    for f in ("binder.ko", "uinput.ko"): shutil.copy2(os.path.join(src, f), o)
    open(o + "/uname-v", "w").write("\n".join(members) + "\n")
    print(name, len(members), "; ".join(sorted(d.split("/fwscan/kindle-")[1] for d in scan if key(d) == k)))
