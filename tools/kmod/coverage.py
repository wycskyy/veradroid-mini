#!/usr/bin/env python3
# coverage.py: binder coverage table (markdown) for every legacy Kindle firmware scanned by fwkscan.py
import os, glob, re, hashlib, collections
B = "$WORK/binder-all"
MODELS = [("kindle-paperwhite-2", "PW2（6 代）"), ("kindle-basic-2014", "KT2（入门款 7 代）"), ("kindle-voyage", "Voyage"),
          ("kindle-paperwhite-3", "PW3（7 代）"), ("kindle-basic-2016", "KT3（入门款 8 代）"), ("kindle-oasis-1", "Oasis 1"),
          ("kindle-oasis-2", "Oasis 2"), ("kindle-paperwhite-4", "PW4（10 代）"), ("kindle-kt4", "KT4（入门款 2019）"), ("kindle-oasis-3", "Oasis 3")]
def sets_from(root):
    s = {}
    for f in glob.glob(root + "/*/uname-v"):
        for l in open(f):
            if l.strip(): s.setdefault(l.strip(), os.path.basename(os.path.dirname(f)))
    return s
old = sets_from(B + "/veradroid-pw6/kmod/4.1.15-lab126")          # what the live bundle ships
new = sets_from(B + "/bootkmod/4.1.15-lab126"); old30 = sets_from(B + "/bootkmod/3.0.35-lab126")
NEWBUILT = {"oa2-595", "oa2-51011", "oa2-5102", "oa2-5112", "pw4-51012", "kt4-5121", "kt4-5125", "kt4-5135", "pw4-5135", "pw4-5121", "oa2-5121", "pw4-5124", "oa2-5123", "oa2-5124"}
CRCFIX = {"pw4-5124", "oa2-5123", "oa2-5124"}
EMU = {  # (model, version): what ran on the eink emulator in this session
    ("kindle-basic-2016", "5.16.2.1.1"): "模拟器：安装 + Android 开机完成 + 三模块",
    ("kindle-basic-2016", "5.14.1"): "模拟器：insmod + bindertest + zram",
    ("kindle-basic-2016", "5.12.1"): "模拟器：insmod + bindertest + zram",
    ("kindle-oasis-2", "5.13.3"): "模拟器：insmod + bindertest",
    ("kindle-paperwhite-4", "5.13.3"): "模拟器：insmod + bindertest",
    ("kindle-oasis-2", "5.12.1"): "模拟器：insmod + bindertest",
    ("kindle-paperwhite-4", "5.12.4"): "模拟器：insmod + bindertest；安装 + Android 开机完成",
    ("kindle-basic-2016", "5.9.7"): "模拟器：insmod + bindertest + zram",
    ("kindle-oasis-2", "5.11.2"): "模拟器：insmod + bindertest",
}
for l in open(B + "/emu-extra.txt") if os.path.exists(B + "/emu-extra.txt") else []:
    m, v, t = l.rstrip("\n").split("|"); EMU[(m, v)] = t
real = collections.defaultdict(lambda: [0, 0])
for l in open(B + "/diagev.txt"):
    p = l.rstrip("\n").split("|")
    if len(p) < 6: continue
    m = re.search(r"(#\d+ .*UTC \d{4})", p[2] or "")
    if not m: continue
    k = re.sub(r"\s+", " ", m.group(1)); real[k][0] += int(p[3] or 0) > 0; real[k][1] += int(p[4] or 0) > 0
rows = []; emuset = collections.defaultdict(list)
cnt = collections.Counter()
for mod, label in MODELS:
    for d in sorted(glob.glob(B + "/fwscan/%s/*/" % mod), key=lambda x: [int(n) for n in x.rstrip("/").split("/")[-1].split(".")], reverse=True):
        v = d.rstrip("/").split("/")[-1]
        bn = open(d + "banner").read()
        mm = re.search(r"Linux version (\S+) .*\) (#.*)$", bn, re.M)
        rel, uv = mm.group(1), re.sub(r"\s+", " ", mm.group(2).strip())
        cfg = open(d + "config").read()
        ev = []
        if (mod, v) in EMU: ev.append(EMU[(mod, v)])
        r = real.get(uv)
        if r and r[0]: ev.append("真机：%d 份诊断里模块已加载、%d 份开机完成" % (r[0], r[1]))
        if rel == "3.0.35-lab126" and uv in old30:
            src = "本次新编：3.0.35/%s（该固件配置单独编，偏移已核对）" % old30[uv]; cat = "本次新编"
            if not ev: ev.append("固件包无 U-Boot，模拟器建不了；需真机验证")
        elif rel == "3.0.35-lab126":
            src = ("已有：3.0.35 binder-compatbrk.ko（COMPAT_BRK，配置与 Voyage 5.13.6 相同）" if "CONFIG_COMPAT_BRK=y" in cfg
                   else "已有：3.0.35 binder.ko（配置与 PW3 5.16.2.1.1 相同）")
            if mod == "kindle-oasis-1": src = src.replace("相同）", "仅驱动 / VMSPLIT_2G 不同，见说明）")
            cat = "已有模块"
        elif rel == "3.10.53-lab126":
            src = "本次新编：boot/kmod/3.10.53-lab126/kt3-5162（亚马逊 5.16.2.1.1 源码，config 全同）"; cat = "本次新编"
            if not ev: ev.append("config（5.8.2.1 只多 IPv6）+ 偏移与已验证固件一致；需真机验证")
        else:
            s_old, s_new = old.get(uv), new.get(uv)
            if s_old: src, cat = "已有：4.1.15/%s" % s_old, "已有模块"
            elif s_new in NEWBUILT:
                src = "本次新编：4.1.15/%s%s" % (s_new, "（CRC 修正：binder 3 个导入符号，偏移已核对）" if s_new in CRCFIX else "（亚马逊源码，全部 CRC 与设备一致）")
                cat = "本次新编"
            elif s_new: src, cat = "本次追加：4.1.15/%s（config 和全部导出 CRC 与套件内核相同）" % s_new, "本次追加"
            else: src, cat = "无（未覆盖）", "无"
            if cat.startswith("本次") and not ev: ev.append("需真机验证（CRC 已逐个核对）")
        cnt[cat] += 1
        setname = (re.search(r"(4\.1\.15/[a-z0-9-]+|kt3-5162|binder-compatbrk|binder\.ko)", src) or [None])[0] if cat != "无" else None
        if (mod, v) in EMU and setname: emuset[setname].append("%s %s" % (label.split("（")[0], v))
        rows.append([label, v, rel.replace("-lab126", ""), uv, src, ev, setname])
print("| 机型 | 固件 | 内核 | uname -v | binder 来源 | 验证 |")
print("|---|---|---|---|---|---|")
for label, v, rel, uv, src, ev, setname in rows:
    sib = [x for x in emuset.get(setname, []) if x != "%s %s" % (label.split("（")[0], v)]
    if sib and not any(e.startswith("模拟器") for e in ev):
        ev = [e.replace("需真机验证", "同一套模块已在模拟器（%s）验证；本固件需真机验证" % "、".join(sib[:2])) if "需真机验证" in e else e for e in ev]
    print("| %s | %s | %s | `%s` | %s | %s |" % (label, v, rel, uv, src, "；".join(ev) or "—"))
print()
print("统计：" + "，".join("%s %d" % kv for kv in cnt.most_common()))
