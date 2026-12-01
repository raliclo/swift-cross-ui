#!/usr/bin/env python3
# Prints the mean colour of a 5x5 box of a PNG, centred on (x, y), as "R G B A".
#
#   python3 png_pixel.py shot.png 540 1200
#
# Read-only and standard library only (zlib), so it runs wherever the test
# scripts run: macOS, the Linux CI runners and MSYS2. It reads what
# `# expect: pixel` lines in action files need -- 8-bit RGB or RGBA,
# non-interlaced, which is what adb screencap, screencapture and the GTK and
# WinUI capture scripts write -- and exits 2 on anything else rather than
# guess.
#
# 印出 PNG 中以 (x, y) 為中心、5x5 方塊的平均顏色，格式為「R G B A」。只讀檔、只用標準函式庫(zlib),
# 因此在測試腳本能跑的地方都能跑。只讀動作檔 `# expect: pixel` 需要的格式：8 位元 RGB 或 RGBA、
# 非交錯；其他格式以 2 結束，而不是猜。
import struct
import sys
import zlib


def read_png(path):
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        sys.exit(f"png_pixel: {path} is not a PNG")
    pos, idat, header = 8, [], None
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos : pos + 4])
        kind = data[pos + 4 : pos + 8]
        body = data[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat.append(body)
        elif kind == b"IEND":
            break
    width, height, depth, colour, _, _, interlace = header
    if depth != 8 or colour not in (2, 6) or interlace != 0:
        print(f"png_pixel: unsupported PNG (depth {depth}, colour type {colour}, interlace {interlace})", file=sys.stderr)
        sys.exit(2)
    bpp = 4 if colour == 6 else 3
    raw = zlib.decompress(b"".join(idat))
    stride = width * bpp
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(height):
        kind = raw[i]
        line = bytearray(raw[i + 1 : i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if kind == 1:
                line[x] = (line[x] + a) & 255
            elif kind == 2:
                line[x] = (line[x] + b) & 255
            elif kind == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + pred) & 255
        rows.append(line)
        prev = line
    return width, height, bpp, rows


def main():
    if len(sys.argv) != 4:
        print("usage: png_pixel.py PNG X Y", file=sys.stderr)
        sys.exit(64)
    width, height, bpp, rows = read_png(sys.argv[1])
    cx, cy = int(sys.argv[2]), int(sys.argv[3])
    sums, n = [0, 0, 0, 0], 0
    for y in range(cy - 2, cy + 3):
        for x in range(cx - 2, cx + 3):
            if 0 <= x < width and 0 <= y < height:
                px = rows[y][x * bpp : x * bpp + bpp]
                for k in range(3):
                    sums[k] += px[k]
                sums[3] += px[3] if bpp == 4 else 255
                n += 1
    if n == 0:
        print(f"png_pixel: ({cx}, {cy}) is outside the {width}x{height} image", file=sys.stderr)
        sys.exit(3)
    print(" ".join(str(round(s / n)) for s in sums))


if __name__ == "__main__":
    main()
