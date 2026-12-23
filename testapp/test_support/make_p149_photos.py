#!/usr/bin/env python3
"""Synthetic photos for P149, so that no test ever needs a person's.

    python3 -I testapp/test_support/make_p149_photos.py FOLDER

p149-orange.png 640x480 and p149-teal.png 800x600, each of one colour, and p149-large.png 4000x3000 of
violet noise, about 20 MB that no format can make small. Standard library only.

P149 用的合成照片，測試因此永遠不需要某個人的照片：單色的 p149-orange.png(640x480)與 p149-teal.png(800x600),以及紫色雜訊的
p149-large.png(4000x3000),約 20 MB,任何格式都無法壓小。只用標準函式庫。
"""
import os
import random
import struct
import sys
import zlib


def png(path, width, height, color, noise=0):
    random.seed(149)
    packer = zlib.compressobj(1)
    data = b""
    for _ in range(height):
        row = bytes(color) * width
        if noise:
            grain = random.randbytes(len(row))
            row = bytes(c + (g & noise) for c, g in zip(row, grain))
        data += packer.compress(b"\0" + row)
    data += packer.flush()

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    with open(path, "wb") as file:
        file.write(b"\x89PNG\r\n\x1a\n"
                   + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                   + chunk(b"IDAT", data) + chunk(b"IEND", b""))
    print(path, f"{width}x{height}", os.path.getsize(path), "bytes")


folder = sys.argv[1]
os.makedirs(folder, exist_ok=True)
png(os.path.join(folder, "p149-orange.png"), 640, 480, (240, 120, 0))
png(os.path.join(folder, "p149-teal.png"), 800, 600, (0, 150, 140))
png(os.path.join(folder, "p149-large.png"), 4000, 3000, (100, 40, 200), noise=31)
