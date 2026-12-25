"""The picture P152 and P153 look for, as raw BGRx frames on standard output.

    python3 -I p152_pattern.py right|wrong|black WIDTH HEIGHT FPS [SECONDS]

"right" is   red  | green   with a block in the middle that is white for half a second and black for the next.
             -----+-------
             blue | yellow
"wrong" is the same turned by 180 degrees, which no mirroring makes right; "black" is a camera with its lid on.
Without SECONDS it goes on in real time until the reader goes away; with it, that many seconds are written at once.
p152_virtual_camera.cpp draws the same on Windows; keep them the same.

P152 與 P153 要找的畫面，以原始 BGRx 幀寫到標準輸出。「right」:左上紅、右上綠、左下藍、右下黃，中央方塊每半秒在白與黑之間切換;「wrong」是旋轉 180 度的
同一張圖，任何鏡像都無法讓它變對;「black」是蓋上鏡頭蓋的相機。沒有 SECONDS 時以實際速度持續到讀取端離開；有的話一次寫出那麼多秒。Windows 上由
p152_virtual_camera.cpp 畫出同樣的圖；兩者必須相同。
"""
import sys
import time

RED, GREEN, BLUE, YELLOW = (bytes((b, g, r, 0)) for r, g, b in
                            ((230, 20, 20), (20, 200, 20), (20, 20, 230), (230, 220, 20)))


def picture(kind, width, height, lit):
    if kind == "black":
        return bytes(width * height * 4)
    corners = [RED, GREEN, BLUE, YELLOW]
    if kind == "wrong":
        corners.reverse()
    side, half_block = width * 3 // 8, width // 8
    block = (b"\xff\xff\xff\x00" if lit else bytes(4)) * (half_block * 2)
    rows = []
    for y in range(height):
        left, right = corners[:2] if y < height // 2 else corners[2:]
        middle = block if height * 3 // 8 <= y < height * 5 // 8 else left * half_block + right * half_block
        rows.append(left * side + middle + right * (width - side - half_block * 2))
    return b"".join(rows)


def main():
    kind, width, height, rate = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
    seconds = float(sys.argv[5]) if len(sys.argv) > 5 else None
    if kind not in ("right", "wrong", "black"):
        sys.exit(f"no pattern {kind}")
    pictures = [picture(kind, width, height, lit) for lit in (False, True)]
    start, index = time.monotonic(), 0
    try:
        while seconds is None or index < seconds * rate:
            sys.stdout.buffer.write(pictures[index * 2 // rate % 2])
            index += 1
            if seconds is None:
                sys.stdout.buffer.flush()
                time.sleep(max(0, start + index / rate - time.monotonic()))
    except BrokenPipeError:
        sys.stderr.close()


main()
