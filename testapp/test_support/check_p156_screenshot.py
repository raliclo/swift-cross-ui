#!/usr/bin/env python3
"""Check in P156's screenshots that every material and glass shows what is behind it.

Give it all final screenshots of a run. Each says itself which run it is: `-p156 fake` has a black square in the top
right corner, `-p156 swap` has blue on the left. All three must be there; the plain and the swapped one must pass, and
the fake one must fail in the eleven effect rows above the buttons, which is the proof that this check can fail. The two
buttons have fills of their own and so cannot be compared with each other: each is compared with itself over the
swapped sheet.

在 P156 的截圖中檢查每種材質與玻璃都顯示其後方的內容。請給它一次執行的所有最終截圖；每張自己說明是哪一次：`-p156 fake` 右上角有黑色
方塊,`-p156 swap` 左側為藍色。三種都必須存在；一般與對調的必須通過，fake 的必須在按鈕以上的十一列效果都失敗——那正是此檢查可能失敗的證明。
兩個按鈕各有自己的填色，無法互相比較，因此各自與底圖對調後的自己比較。
"""
import sys
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_p132_screenshot import read_png  # noqa: E402

WIDE = ((60, 108), (252, 300))
# One period of the stripes, between a button's text and the lens at the end of Apple's glass.
# 條紋的一個週期，位於按鈕文字與 Apple 玻璃末端的透鏡之間。
NARROW = ((48, 60), (303, 315))
# name, sampled x ranges, a point just outside the shape from the row's top left corner
# 名稱、取樣的 x 範圍、形狀外緣的一點(由該列左上角起算)
ROWS = [
    ("ultraThin", WIDE, (3, 2)), ("thin", WIDE, (3, 2)), ("regular", WIDE, (3, 2)), ("thick", WIDE, (3, 2)),
    ("ultraThick", WIDE, (3, 2)), ("bar", WIDE, (3, 2)), ("glass regular", WIDE, (3, 2)),
    ("glass clear", WIDE, (3, 2)), ("glass tint", WIDE, (3, 2)), ("glass tent", WIDE, (15, 2)),
    ("group", NARROW, (3, 2)), ("buttons", NARROW, None), ("glass identity", WIDE, None),
]


def is_green(p):
    return p[1] > 110 and p[0] < 90 and p[2] < 135 and p[1] - p[2] > 35


class Scene:
    def __init__(self, filename):
        self.width, self.height, self.channels, self.pixels = read_png(filename)
        # The scene lies between the outer corners of the two green squares.
        # 場景位於兩個綠色方塊的外側角落之間。
        columns, rows = {}, {}
        for y in range(self.height):
            for x in range(self.width):
                if is_green(self.raw(x, y)):
                    columns[x] = columns.get(x, 0) + 1
                    rows[y] = rows.get(y, 0) + 1
        need = 10
        xs = [x for x, n in columns.items() if n >= need]
        ys = [y for y, n in rows.items() if n >= need]
        assert xs and ys, "the green squares are not visible / 看不到綠色方塊"
        self.left, self.top = min(xs), min(ys)
        self.xscale = (max(xs) + 1 - self.left) / 360
        self.yscale = (max(ys) + 1 - self.top) / 650
        assert abs(self.xscale / self.yscale - 1) < 0.03, (
            f"the scene is cut or stretched / 場景被裁切或拉伸: {self.xscale:.3f} x {self.yscale:.3f}")

    def raw(self, x, y):
        i = (y * self.width + x) * self.channels
        return tuple(self.pixels[i:i + 3])

    def at(self, x, y):
        return self.raw(int(self.left + x * self.xscale), int(self.top + y * self.yscale))

    def strip(self, span, y):
        """The mean colour of a horizontal strip and how much it varies. / 水平條帶的平均色與其變化程度。"""
        step = 0.5
        points = [self.at(span[0] + step * (n + 0.5), y) for n in range(int((span[1] - span[0]) / step))]
        mean = [sum(p[c] for p in points) / len(points) for c in range(3)]
        spread = max((sum((p[c] - mean[c]) ** 2 for p in points) / len(points)) ** 0.5 for c in range(3))
        return mean, spread

    def sides(self, spans, y):
        """How much redder the left is than the right, and the stripes' contrast.
        左側比右側紅多少，以及條紋的對比。"""
        (left, a), (right, b) = (self.strip(span, y) for span in spans)
        return (left[0] - left[2]) - (right[0] - right[2]), (a + b) / 2


def check(filename):
    scene = Scene(filename)
    fake = max(scene.at(350, 10)) < 60
    apple = Path(filename).name.startswith(("p156-ios", "p156-macos-final"))
    bare, _ = scene.sides(WIDE, 25)
    kind = "fake" if fake else "swapped" if bare < 0 else "plain"
    print(f"{filename}: {kind}, scale {scene.xscale:.2f}")
    failures = {}
    follows = {}
    for index, (name, spans, corner) in enumerate(ROWS):
        top = 30 + 46 * index
        bare, bare_contrast = scene.sides(spans, top - 5)
        assert abs(bare) > 100 and bare_contrast > 40, f"the sheet is not visible above {name} / 看不到底圖"
        # Away from the text's height nothing differs, so three lines are averaged.
        # 文字高度以外並無差異，因此取三條線平均。
        lines = [scene.sides(spans, top + y) for y in (12, 18, 24)]
        side = sum(line[0] for line in lines) / 3 * (1 if bare > 0 else -1)
        contrast = sum(line[1] for line in lines) / 3
        follows[name] = side
        # A sharp translucent fill weakens the stripes and the sides alike; a blur only the stripes.
        # 清晰的半透明填色會同等減弱條紋與兩側色差；模糊只減弱條紋。
        sharpness = (contrast / max(side, 1)) / (bare_contrast / abs(bare))
        wrong = []
        if name == "glass identity":
            if contrast < 0.8 * bare_contrast:
                wrong.append("the control is not the bare sheet / 對照組不是原樣的底圖")
        elif name == "buttons":
            # Their sides are compared across the screenshots, below. / 兩側色差在下方跨截圖比較。
            if contrast > 0.35 * bare_contrast:
                wrong.append("not blurred / 沒有模糊")
        elif name == "glass tint" and apple and contrast >= 2:
            # Apple's tint covers the sides' colours but lets the stripes through faintly.
            # Apple 的染色蓋過兩側的顏色，但仍隱約透出條紋。
            pass
        elif side < 8:
            wrong.append("not sampled / 沒有取樣")
        elif sharpness > (0.35 if name != "glass clear" else 0.9 if apple else 0.6):
            # Apple's clear glass is a lens that hardly blurs; a bare fill has 1.
            # Apple 的 clear 玻璃是幾乎不模糊的透鏡；單純的填色為 1。
            wrong.append("not blurred / 沒有模糊")
        if side >= 8 and name not in ("glass tint", "buttons"):
            # Red over the red half and blue over the blue one, not merely different: GSK's pink for a node it
            # cannot draw once passed as "sampled". / 紅色半邊上偏紅、藍色半邊上偏藍，而不只是兩者不同:GSK 對畫不出的節點所用的
            # 粉紅色曾因此被當成「有取樣」。
            halves = [scene.strip(span, top + 18)[0] for span in spans]
            red, blue = halves if bare > 0 else reversed(halves)
            if red[0] - red[2] < 2 or blue[2] - blue[0] < 2:
                wrong.append(f"not the colours behind it / 不是後方的顏色: {red[0]:.0f},{red[1]:.0f},{red[2]:.0f} "
                             f"{blue[0]:.0f},{blue[1]:.0f},{blue[2]:.0f}")
        if corner:
            outside = scene.at(36 + corner[0] + 0.5, top + corner[1])
            above = scene.at(36 + corner[0] + 0.5, top - 5)
            if max(abs(a - b) for a, b in zip(outside, above)) > 45:
                wrong.append(f"not cut to its shape / 沒有裁成形狀: {outside}, {above}")
        if name == "glass tent" and not fake:
            # Inside at the bottom, and outside if the shape were upside down. / 底部在形狀內；若上下顛倒則在形狀外。
            if scene.strip((48, 60), top + 32)[1] > 0.6 * bare_contrast:
                wrong.append("the shape is upside down / 形狀上下顛倒")
        print(f"  {name:15} side {side:6.1f}  contrast {contrast:5.1f} of {bare_contrast:5.1f}"
              f"  sharpness {sharpness:5.2f}  {'; '.join(wrong) or 'ok'}")
        if wrong:
            failures[name] = wrong
    if not fake and follows["ultraThin"] <= follows["ultraThick"]:
        failures["order"] = ["ultraThin shows no more than ultraThick / ultraThin 透出的不比 ultraThick 多"]
        print(f"  {failures['order'][0]}")
    if fake:
        passed = [name for name, _, _ in ROWS[:-2] if name not in failures]
        assert not passed, f"flat fills pass as an effect / 平面填色被當成效果通過: {passed}"
        assert "glass identity" not in failures, "the control fails / 對照組失敗"
    else:
        assert not failures, f"{len(failures)} rows fail / 列失敗: {', '.join(failures)}"
    top = 30 + 46 * [name for name, _, _ in ROWS].index("buttons")
    strips = [scene.strip(span, top + 18) for span in NARROW]
    return kind, [mean for mean, _ in strips], strips[1][1] if apple else None


def check_buttons(plain, other):
    """How much redder each button is over red than over blue. / 每個按鈕在紅色上比在藍色上紅多少。"""
    change = [(a[0] - a[2]) - (b[0] - b[2]) for a, b in zip(plain, other)]
    return change[0], -change[1]


if __name__ == "__main__":
    # Windows consoles can use a legacy code page. / Windows 主控台可能使用舊編碼。
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    if len(sys.argv) < 2:
        sys.exit("usage / 用法: check_p156_screenshot.py PNG ...")
    kinds, bad = {}, []
    for filename in sys.argv[1:]:
        try:
            kind, buttons, stripes = check(filename)
            kinds[kind] = buttons
            if kind == "plain":
                prominent_stripes = stripes
        except (AssertionError, OSError, ValueError, zlib.error) as error:
            bad.append(f"{filename}: {error}")
    missing = {"plain", "swapped", "fake"} - set(kinds)
    if missing and not bad:
        bad.append(f"no {', '.join(sorted(missing))} screenshot / 缺少截圖")
    if not missing:
        glass, prominent = check_buttons(kinds["plain"], kinds["swapped"])
        print(f"buttons over red against blue: Glass {glass:.1f}, Prominent {prominent:.1f}")
        if prominent_stripes is not None:
            # Tinted as "glass tint" is, so judged as that is. / 與 "glass tint" 同樣染色，因此同樣判斷。
            print(f"  stripes through Prominent: {prominent_stripes:.1f}")
            prominent = 3 if prominent_stripes >= 2 else 0
        if glass < 8 or prominent < 3:
            bad.append(f"a button does not follow the sheet / 按鈕沒有跟著底圖改變: {glass:.1f}, {prominent:.1f}")
    if bad:
        sys.exit("P156 screenshot FAIL / 截圖失敗: " + "\n".join(bad))
    print("P156 screenshot pixels PASS / 截圖像素通過")
