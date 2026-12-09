#!/usr/bin/env python3
"""kimg2.py <uImage|zImage> <out-prefix>: like kimage.py but for gzip zImages (3.0.35 kernels): writes <out>.Image and
<out>.config (IKCONFIG), prints the banner. Falls back to kimage.py's LZO path when there is no gzip payload."""
import sys, zlib, gzip, subprocess, os
data = open(sys.argv[1], 'rb').read(); out = sys.argv[2]
img = None
i = 0
while True:
    i = data.find(b'\x1f\x8b\x08', i)
    if i < 0: break
    try:
        d = zlib.decompressobj(31); img = d.decompress(data[i:])
        if len(img) > 1000000 and b'Linux version' in img: break
    except Exception: pass
    img = None; i += 3
if img is None:
    r = subprocess.run([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'kimage.py'), sys.argv[1], out])
    sys.exit(r.returncode)
open(out + '.Image', 'wb').write(img)
print('Image', len(img))
c = img.find(b'IKCFG_ST')
if c >= 0:
    e = img.find(b'IKCFG_ED', c)
    open(out + '.config', 'wb').write(gzip.decompress(img[c + 8:e])); print('config extracted')
b = img.find(b'Linux version ')
print(img[b:img.find(b'\n', b)].decode(errors='replace'))
