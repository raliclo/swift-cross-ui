#!/usr/bin/env python3
"""Check P132 pixels, independently of its geometry verdict. / 直接檢查 P132 像素，不依賴尺寸判定。"""
import struct
import sys
import zlib
from pathlib import Path


def read_png(filename):
    data = Path(filename).read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "not PNG / 不是 PNG"
    offset, compressed = 8, bytearray()
    while offset < len(data):
        length = struct.unpack_from(">I", data, offset)[0]
        kind, chunk = data[offset + 4:offset + 8], data[offset + 8:offset + 8 + length]
        if kind == b"IHDR":
            width, height, depth, colour, _, _, interlace = struct.unpack(">IIBBBBB", chunk)
            assert depth == 8 and colour in (2, 6) and interlace == 0, "unsupported PNG / 不支援的 PNG 格式"
        elif kind == b"IDAT":
            compressed.extend(chunk)
        offset += length + 12
    channels = 3 if colour == 2 else 4
    stride = width * channels
    raw = zlib.decompress(compressed)
    pixels, previous = bytearray(), bytearray(stride)
    for y in range(height):
        start = y * (stride + 1)
        filtering, row = raw[start], bytearray(raw[start + 1:start + stride + 1])
        for x in range(stride):
            left = row[x - channels] if x >= channels else 0
            above = previous[x]
            upper_left = previous[x - channels] if x >= channels else 0
            if filtering == 1:
                prediction = left
            elif filtering == 2:
                prediction = above
            elif filtering == 3:
                prediction = (left + above) // 2
            elif filtering == 4:
                p = left + above - upper_left
                choices = (left, above, upper_left)
                prediction = min(choices, key=lambda v: abs(p - v))
            else:
                assert filtering == 0, "unknown PNG filter / 未知 PNG 濾波器"
                prediction = 0
            row[x] = (row[x] + prediction) & 255
        pixels.extend(row)
        previous = row
    return width, height, channels, pixels


def check(filename):
    width, height, channels, pixels = read_png(filename)

    def pixel(x, y):
        index = (round(y) * width + round(x)) * channels
        return tuple(pixels[index:index + 3])

    # Find the untouched yellow end of each gradient, so window chrome and DPI do not fix coordinates.
    # 從每條漸層未被覆蓋的黃色端定位，不把標題列或 DPI 寫死在座標中。
    yellow = bytearray(width * height)
    for point in range(width * height):
        i = point * channels
        yellow[point] = pixels[i] > 200 and pixels[i + 1] > 160 and pixels[i + 2] < 70
    anchors = []
    for point in range(width * height):
        if not yellow[point]:
            continue
        queue, yellow[point] = [point], 0
        xmin = xmax = point % width
        ymin = ymax = point // width
        for current in queue:
            x, y = current % width, current // width
            xmin, xmax = min(xmin, x), max(xmax, x)
            ymin, ymax = min(ymin, y), max(ymax, y)
            neighbours = []
            if x: neighbours.append(current - 1)
            if x + 1 < width: neighbours.append(current + 1)
            if y: neighbours.append(current - width)
            if y + 1 < height: neighbours.append(current + width)
            for neighbour in neighbours:
                if yellow[neighbour]:
                    yellow[neighbour] = 0
                    queue.append(neighbour)
        if ymax - ymin + 1 >= max(20, 2 * (xmax - xmin + 1)) and xmax - xmin + 1 >= 3:
            anchors.append((xmin, ymin, (ymax - ymin + 1) / 36))
    anchors.sort(key=lambda a: (a[1], a[0]))
    rows = []
    for anchor in anchors:
        if not rows or anchor[1] - rows[-1][0][1] > 18 * anchor[2]:
            rows.append([])
        rows[-1].append(anchor)
    anchors = [anchor for row in rows for anchor in sorted(row)]
    assert len(anchors) >= 21, f"only {len(anchors)} gradients visible / 漸層顯示不完整"
    assert len(anchors) >= 22, "opacity sample missing / 缺少不透明度混色樣本"
    opacity_anchor = anchors[21]
    anchors = anchors[:21]

    def at(index, x, y):
        ax, ay, scale = anchors[index]
        return pixel(ax + x * scale, ay + y * scale)

    source = at(0, 45, 22)
    failures = []

    def expect(name, actual, expected):
        if max(abs(a - b) for a, b in zip(actual, expected)) > 32:
            failures.append(f"{name}: {actual}, expected / 預期 {tuple(round(v) for v in expected)}")

    for index, name, formula in [
        (1, "multiply", lambda s, d: s * d / 255),
        (2, "screen", lambda s, d: s + d - s * d / 255),
        (10, "difference", lambda s, d: abs(s - d)),
        (11, "exclusion", lambda s, d: s + d - 2 * s * d / 255),
        (19, "plusDarker", lambda s, d: max(0, s + d - 255)),
        (20, "plusLighter", lambda s, d: min(255, s + d)),
    ]:
        backdrop = at(index, 45, 5)
        expect(name, at(index, 45, 22), [formula(s, d) for s, d in zip(source, backdrop)])
    expect("sourceAtop outside / 外緣", at(16, 69, 45), source)
    expect("destinationOver", at(17, 45, 22), at(17, 45, 5))
    expect("destinationOver outside / 外緣", at(17, 69, 45), at(17, 74, 45))
    # destinationOut with no group leaves the window see-through in the hole (the user's decision, 2026-12-01),
    # so the hole shows whatever is behind the window: alpha 0 in a capture with alpha, the screen
    # under xcompmgr on Linux. Each platform's `# expect: pixel ... P132 DESTINATIONOUT` line checks
    # that. Here only the square must be gone: comparing with the window colour failed the correct
    # see-through hole on Linux (CI 47964225246). / 沒有群組的 destinationOut 讓洞處的視窗可看穿(使用者的決定,
    # 2026-12-01),洞裡是視窗後面的東西：有 alpha 的擷圖為 alpha 0,Linux 在 xcompmgr 下是螢幕。由各平台的
    # `# expect: pixel ... P132 DESTINATIONOUT` 行檢查。這裡只確認方塊已消失：與視窗色比對會讓 Linux 正確的可看穿
    # 洞失敗(CI 47964225246)。
    ax, ay, scale = anchors[18]
    hole = (round(ay + 22 * scale) * width + round(ax + 45 * scale)) * channels
    if (channels != 4 or pixels[hole + 3] > 32) and max(abs(a - b) for a, b in zip(at(18, 45, 22), source)) <= 32:
        failures.append(f"destinationOut: {at(18, 45, 22)}, the square is still drawn / 方塊仍被畫出")
    ax, ay, scale = opacity_anchor
    backdrop = pixel(ax + 45 * scale, ay + 5 * scale)
    actual = pixel(ax + 45 * scale, ay + 22 * scale)
    expect("opacity multiply", actual, [d * (0.5 + s / 510) for s, d in zip(source, backdrop)])
    if failures:
        raise AssertionError("; ".join(failures))
    print(f"P132 screenshot pixels PASS / 截圖像素通過: {filename}")


if __name__ == "__main__":
    # Windows consoles can use a legacy code page. / Windows 主控台可能使用舊編碼。
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    if len(sys.argv) < 2:
        sys.exit("usage / 用法: check_p132_screenshot.py PNG ...")
    for filename in sys.argv[1:]:
        try:
            check(filename)
        except (AssertionError, OSError, ValueError, zlib.error) as error:
            sys.exit(f"P132 screenshot FAIL / 截圖失敗: {filename}: {error}")
