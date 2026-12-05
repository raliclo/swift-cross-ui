#!/usr/bin/env python3
"""Reject P30/P39 grayscale spill over the upper controls. / 拒絕灰階效果溢出並遮住上方控制項。"""
import sys
from check_p132_screenshot import read_png


def check(filename):
    width, height, channels, pixels = read_png(filename)
    # Skip system bars. A runaway grayscale shader covered this entire region,
    # leaving only the geometric or hue row below it coloured.
    # 排除系統列。失控的灰階 shader 曾覆蓋整個區域，只留下更下方的幾何或色相列有色彩。
    coloured = total = 0
    for y in range(height * 15 // 100, height // 2):
        for x in range(width // 25, width * 24 // 25):
            index = (y * width + x) * channels
            rgb = pixels[index:index + 3]
            coloured += max(rgb) - min(rgb) > 45
            total += 1
    assert coloured > total / 200, f"upper controls lost colour / 上方控制項失去色彩 ({coloured}/{total})"
    print(f"Effects screenshot pixels PASS / 效果截圖像素通過: {filename}")


if __name__ == "__main__":
    # Windows consoles can use a legacy code page. / Windows 主控台可能使用舊編碼。
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    if len(sys.argv) < 2:
        sys.exit("usage / 用法: check_effects_screenshot.py PNG ...")
    for filename in sys.argv[1:]:
        try:
            check(filename)
        except (AssertionError, OSError, ValueError) as error:
            sys.exit(f"Effects screenshot FAIL / 效果截圖失敗: {filename}: {error}")
