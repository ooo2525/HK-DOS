#!/usr/bin/env python3
"""mkimg.py out.img boot.bin KERNEL.SYS [more files...]  [--320]   (160K or 320K, FAT12, no BPB)"""
import sys, os, struct
args = sys.argv[1:]
ds = '--320' in args
if ds:
    args.remove('--320')
out, boot, *files = args
sectors, spc, root, data0, maxc, media = (640, 2, 7, 10, 316, 0xFF) if ds else (320, 1, 4, 7, 314, 0xFE)
img = bytearray(sectors * 512)
b = open(boot, 'rb').read(); assert len(b) == 512; img[:512] = b
fat = [0xF00 | media, 0xFFF] + [0] * (maxc - 1)
clus = 2
for i, path in enumerate(files):
    data = open(path, 'rb').read()
    name, _, ext = os.path.basename(path).upper().partition('.')
    if i == 0:
        assert (name, ext) == ('KERNEL', 'SYS') and 0 < len(data) <= 58 * 512, 'bad kernel'
    size = spc * 512
    n = (len(data) + size - 1) // size
    assert clus + n <= maxc + 1 and i < root * 16, 'disk full'
    first = clus if n else 0
    for k in range(n):
        fat[clus] = clus + 1 if k < n - 1 else 0xFFF
        chunk = data[k * size:(k + 1) * size]
        pos = (data0 + (clus - 2) * spc) * 512
        img[pos:pos + len(chunk)] = chunk
        clus += 1
    ent = name.ljust(8)[:8].encode() + ext.ljust(3)[:3].encode()
    ent += struct.pack('<B10xHHHI', 0, 12 << 11, (1 << 9) | (12 << 5) | 26, first, len(data))
    img[3 * 512 + i * 32:3 * 512 + i * 32 + 32] = ent
packed = bytearray()
if len(fat) % 2:
    fat.append(0)
for a, c in zip(fat[0::2], fat[1::2]):
    packed += bytes([a & 255, (a >> 8) | ((c & 15) << 4), c >> 4])
for s in (1, 2):
    img[s * 512:s * 512 + len(packed)] = packed
open(out, 'wb').write(img)
