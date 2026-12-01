#!/usr/bin/env python3
# Prints the mean colour of a 5x5 box of a PNG, centred on (x, y), as "R G B A".
#
#   python3 png_pixel.py shot.png 540 1200
#   python3 png_pixel.py --expect "X,Y R,G,B TOL NAME" shot.png [behind.png]
#
# --expect judges one `# expect: pixel` line (the text after "pixel ") and is
# what every harness calls, so the forms live in one place:
#   X,Y R,G,B TOL NAME   each channel within TOL of R,G,B
#   X,Y alpha<=T NAME    alpha at most T: see-through, for captures of a window
#                        that keep its alpha (screencapture -l, wincap)
#   X,Y behind TOL NAME  within TOL of behind.png there: see-through, for a
#                        capture of the whole screen (adb screencap), where a
#                        transparent window shows what is behind it
# It prints NAME PASS or FAIL with the colour read, and exits 0 met, 1 not met,
# 2 nothing to read (no screenshot, no behind capture, outside the image).
# --expect 判定一行 `# expect: pixel`(「pixel 」之後的文字),每個 harness 都呼叫它，各種形式只在這裡實作:
# R,G,B TOL 為逐通道比對;alpha<=T 為透明(保留 alpha 的視窗擷圖);behind TOL 為與 behind.png 同處相同
# (整個螢幕的擷圖中，透明視窗露出其後方)。印出 名稱 PASS/FAIL 與讀到的顏色，結束碼 0 達成、1 未達成、2 無從讀取。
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
import os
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


def mean(path, cx, cy):
    """The mean R, G, B, A of the 5x5 box at (cx, cy), or None outside the image."""
    width, height, bpp, rows = read_png(path)
    sums, n = [0, 0, 0, 0], 0
    for y in range(cy - 2, cy + 3):
        for x in range(cx - 2, cx + 3):
            if 0 <= x < width and 0 <= y < height:
                px = rows[y][x * bpp : x * bpp + bpp]
                for k in range(3):
                    sums[k] += px[k]
                sums[3] += px[3] if bpp == 4 else 255
                n += 1
    return [round(s / n) for s in sums] if n else None


def check(spec, shot, behind):
    """One `# expect: pixel` line (what follows "pixel "): (status, message). 0 met, 1 not, 2 unreadable."""
    words = spec.split()
    if len(words) < 3 or "," not in words[0]:
        return 2, f"malformed pixel expectation: {spec}"
    xy, kind = words[0], words[1]
    x, y = (int(v) for v in xy.split(","))
    if kind.startswith("alpha<="):
        limit, name = int(kind[len("alpha<="):]), " ".join(words[2:])
    else:
        tol, name = int(words[2]), " ".join(words[3:])
    if not shot or not os.path.isfile(shot):
        return 2, f"{name}: no colour read at {xy} (no final screenshot)"
    got = mean(shot, x, y)
    if got is None:
        return 2, f"{name}: {xy} is outside {os.path.basename(shot)}"
    where = f"at {xy} of {os.path.basename(shot)}"
    if kind.startswith("alpha<="):
        ok = got[3] <= limit
        detail = f"rgba={got[0]},{got[1]},{got[2]},{got[3]} {where}, want alpha <= {limit}"
    elif kind == "behind":
        if not behind or not os.path.isfile(behind):
            return 2, f"{name}: no capture of what is behind the window"
        want = mean(behind, x, y)
        ok = all(abs(got[k] - want[k]) <= tol for k in range(3))
        detail = f"rgb={got[0]},{got[1]},{got[2]} {where}, want what is behind the window, {want[0]},{want[1]},{want[2]} within {tol}"
    else:
        want = [int(v) for v in kind.split(",")]
        ok = all(abs(got[k] - want[k]) <= tol for k in range(3))
        detail = f"rgb={got[0]},{got[1]},{got[2]} {where}, want {kind} within {tol}"
    verdict = "PASS" if ok else "FAIL"
    return (0 if ok else 1), f"{name} {verdict} {detail}"


def main():
    if len(sys.argv) in (4, 5) and sys.argv[1] == "--expect":
        status, message = check(sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) == 5 else "")
        print(message)
        sys.exit(status)
    if len(sys.argv) != 4:
        print("usage: png_pixel.py PNG X Y | png_pixel.py --expect SPEC SHOT [BEHIND]", file=sys.stderr)
        sys.exit(64)
    got = mean(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]))
    if got is None:
        print(f"png_pixel: ({sys.argv[2]}, {sys.argv[3]}) is outside the image", file=sys.stderr)
        sys.exit(3)
    print(" ".join(str(v) for v in got))


if __name__ == "__main__":
    main()
