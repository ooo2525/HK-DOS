#!/usr/bin/env python3
"""mkimg.py out.img boot.bin KERNEL.SYS [more files...]  (160K, FAT12, no BPB)"""
import sys, os, struct
out, boot, *files = sys.argv[1:]
img = bytearray(320 * 512)
b = open(boot, 'rb').read(); assert len(b) == 512; img[:512] = b
fat = [0xFFE, 0xFFF] + [0] * 313
clus = 2
for i, path in enumerate(files):
    data = open(path, 'rb').read()
    name, _, ext = os.path.basename(path).upper().partition('.')
    if i == 0:
        assert (name, ext) == ('KERNEL', 'SYS') and 0 < len(data) <= 58 * 512, 'bad kernel'
    n = (len(data) + 511) // 512
    assert clus + n <= 315 and i < 64, 'disk full'
    first = clus if n else 0
    for k in range(n):
        fat[clus] = clus + 1 if k < n - 1 else 0xFFF
        chunk = data[k * 512:(k + 1) * 512]
        img[(clus + 5) * 512:(clus + 5) * 512 + len(chunk)] = chunk
        clus += 1
    ent = name.ljust(8)[:8].encode() + ext.ljust(3)[:3].encode()
    ent += struct.pack('<B10xHHHI', 0, 0, (1 << 9) | (12 << 5) | 26, first, len(data))
    img[3 * 512 + i * 32:3 * 512 + i * 32 + 32] = ent
packed = bytearray()
fat.append(0)
for a, c in zip(fat[0::2], fat[1::2]):
    packed += bytes([a & 255, (a >> 8) | ((c & 15) << 4), c >> 4])
for s in (1, 2):
    img[s * 512:s * 512 + len(packed)] = packed
open(out, 'wb').write(img)
