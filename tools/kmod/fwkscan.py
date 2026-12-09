#!/usr/bin/env python3
"""fwkscan.py <out-dir> <versions.txt>: for each "<eink-model> <version> ..." line, download Amazon's full update
(FTVDB URL + MD5, via the eink-emulator ftvdb module), unpack it with kindletool, keep only the kernel
(uImage for 3.x, boot.img for 4.1) and record banner + IKCONFIG (+ every exported CRC for MODVERSIONS kernels).
Results: <out>/<model>/<version>/{banner,config,crcs,kallsyms.gz}, one line per release in <out>/kernels.tsv."""
import os, sys, json, subprocess, shutil, tempfile, hashlib, glob, pathlib
EMU = "$WORK/emulators/eink-emulator"
TOOLS = "$AOSP_WORK/kmod/imx41/tools"
sys.path.insert(0, EMU)
from eink_emulator import ftvdb
models = json.load(open(EMU + "/models.json"))
out = os.path.abspath(sys.argv[1]); os.makedirs(out, exist_ok=True)
env = dict(os.environ, LD_LIBRARY_PATH="$WORK/binder-all/libarchive/x/usr/lib/x86_64-linux-gnu")
cache = {}
for line in open(sys.argv[2]):
    p = line.split()
    if len(p) < 2: continue
    m, v = p[0], p[1]
    d = os.path.join(out, m, v)
    if os.path.exists(os.path.join(d, "banner")): continue
    os.makedirs(d, exist_ok=True)
    defn = models[m]; pkg = defn["ftvdb_package"]
    if pkg not in cache: cache[pkg] = {r.version: r for r in ftvdb.releases(pkg)}
    rel = cache[pkg].get(v)
    if not rel: open(d + "/error", "w").write("not in FTVDB\n"); continue
    tmp = tempfile.mkdtemp(prefix="fwk-", dir=out)
    try:
        b = ftvdb.fetch(rel, pathlib.Path(tmp) / "u.bin")
        subprocess.run(["kindletool", "extract", str(b), tmp + "/x"], check=True, env=env, stdout=subprocess.DEVNULL)
        os.unlink(str(b))
        ks = [f for f in glob.glob(tmp + "/x/**/*", recursive=True) if os.path.basename(f) in ("uImage", "boot.img")]
        open(d + "/kfiles", "w").write("\n".join(sorted(f[len(tmp) + 3:] for f in ks)) + "\n")
        ri = defn.get("recovery_import", {})
        want = ri.get("kernel") or ri.get("boot_image")
        k = os.path.join(tmp, "x", want) if want and os.path.exists(os.path.join(tmp, "x", want)) else None
        if not k:
            ks2 = [f for f in ks if "diag" not in f]
            k = ks2[0] if len(ks2) == 1 else None
        if not k: open(d + "/error", "w").write("kernel not found / ambiguous\n"); print(m, v, "NOKERNEL", flush=True); continue
        shutil.copy(k, d + "/kernel")
        r = subprocess.run(["python3", "$WORK/binder-all/kimg2.py", d + "/kernel", d + "/k"], capture_output=True, text=True)
        open(d + "/banner", "w").write(r.stdout + r.stderr)
        if os.path.exists(d + "/k.config"): os.rename(d + "/k.config", d + "/config")
        cfg = open(d + "/config").read() if os.path.exists(d + "/config") else ""
        if "CONFIG_MODVERSIONS=y" in cfg and os.path.exists(d + "/k.Image"):
            with open(d + "/kallsyms", "w") as f: subprocess.run(["python3", TOOLS + "/kimgsyms.py", d + "/k.Image"], stdout=f)
            with open(d + "/crcs", "w") as f: subprocess.run(["python3", TOOLS + "/kcrc.py", d + "/k.Image", d + "/kallsyms"], stdout=f)
            subprocess.run(["gzip", "-f", d + "/kallsyms"])
        if os.path.exists(d + "/k.Image"): os.unlink(d + "/k.Image")
        pass
        uv = ""
        for l in open(d + "/banner"):
            if l.startswith("Linux version"): uv = l.strip()
        crc = ""
        if os.path.exists(d + "/crcs"):
            rows = sorted(l for l in open(d + "/crcs") if l.strip())
            crc = "%d:%s" % (len(rows), hashlib.md5("".join(rows).encode()).hexdigest()[:12])
        flags = ",".join(x for x in ("MODVERSIONS", "COMPAT_BRK", "SMP", "PREEMPT", "ANDROID_BINDER_IPC", "INPUT_UINPUT", "ZRAM", "TUN", "NAMESPACES") if ("CONFIG_%s=y" % x) in cfg)
        with open(out + "/kernels.tsv", "a") as f: f.write("\t".join([m, v, uv, flags, crc]) + "\n")
        print(m, v, uv, flags, crc, flush=True)
    except Exception as e:
        open(d + "/error", "w").write(repr(e) + "\n"); print(m, v, "ERROR", e, flush=True)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
