#!/usr/bin/env zsh
# Captures to testapp/output/screenshots/<label>-<timestamp>.png, in two
# priorities.
#
#   priority 1  with -w, wincap asks DWM to render that window through
#               Windows Graphics Capture, then PrintWindow fallback
#   desktop     without -w, gdigrab reads the composited desktop
#
# Desktop capture is used only when no -w is given. A named-window capture that
# wincap cannot complete fails instead of substituting a desktop screenshot.
#
# The old gdigrab window path went through BitBlt, which returns black for some
# top-level window styles and can hang when called from this script. Windows
# `-w` therefore uses `wincap.cpp` only: Windows Graphics Capture first,
# PrintWindow as a fallback,
# a non-black bitmap check, and BMP-to-PNG conversion. Desktop capture remains
# available only when explicitly requested by omitting -w.
#
# 擷取結果輸出至 testapp/output/screenshots/<label>-<timestamp>.png，分為兩個優先序。
#
#   優先序 1  指定 -w 時，wincap 透過 PrintWindow(PW_RENDERFULLCONTENT) 要求 DWM
#             算繪該視窗
#   desktop     未指定 -w 時，gdigrab 讀取合成後的桌面
#
# 只有未指定 -w 時才使用 desktop capture。指定視窗但 wincap 無法擷取時會失敗，不再以
# desktop screenshot 替代。
#
# 舊的 gdigrab 視窗路徑走 BitBlt，對若干 top-level window styles 會回傳全黑，且在此腳本
# 中可能卡住。因此 Windows `-w` 只使用 `wincap.cpp`：先嘗試 Windows Graphics Capture，
# 再以 PrintWindow 作 fallback，
# 非黑 bitmap 檢查，以及 BMP-to-PNG 轉換。只有明確省略 -w 時才使用 desktop capture。
#
# The wait differs by path. Window capture sleeps, then asks wincap for one
# rendered image. Desktop capture still waits by grabbing one frame per second
# and overwriting the same file, so the file always holds the most recent frame.
# 等待方式依路徑不同。視窗擷取會先 sleep，再請 wincap 取得一張已算繪影像。桌面擷取仍靠每秒
# 抓一張並覆寫同一個檔案，因此檔案內容永遠是最新的一張。
#
# Exit codes, which are the interface:
#
#   0  an image was written and it has content
#   1  no image was written
#   3  this host has no capture path at all
#   4  an image WAS written and was then rejected on content; the file is kept
#
# 4 exists because 1 was carrying both "nothing was produced" and "a picture was
# taken and judged too black to keep", and those two need opposite responses:
# the first points at the capture tool, the window handle or the host; the
# second proves only that the attempted capture has no usable content.
#
# Measured 2026-09-07. A WSLg sweep recorded 47 rows as `screenshot.zsh produced
# no image` while 56 PNGs written that same day sat in output/screenshots -- not
# one of them zero-byte, 1796..3505 bytes each. The wincap log kept beside one
# of them reads
#
#     window: [WARN:COPY MODE] P11 sliders, scrollbars and pickers (Ubuntu)
#     size: 788x649  exstyle: 0x80100
#     PrintWindow: true  non-black: 19922/511412 (3.8%)
#
# The picture was taken. It was 96.2% black, so the 5000-byte floor at the end
# of capture_with_wincap rejected it and this script exited 1, which the caller
# read as "no image". A later run of the same app and window measured 92.1%
# non-black. The contrast proves the first image was unusable, while renderer,
# bridge and capture logs are still needed to identify why.
#
# 結束碼即為它的介面：
#
#   0  已寫出影像且影像有內容
#   1  沒有寫出任何影像
#   3  本主機根本沒有擷取路徑
#   4  影像**已**寫出，之後才因內容被否決；檔案予以保留
#
# 之所以要有 4，是因為 1 同時承載了「什麼都沒產出」與「拍到了，但被判定太黑而不予採用」這兩件事，
# 而它們需要的是不同回應：前者指向擷取工具、視窗 handle 或主機，後者只證明該次擷取沒有可用內容。
#
# 2026-09-07 實測。一次 WSLg sweep 記下 47 列 `screenshot.zsh produced no image`，而同一天寫出的
# 56 張 PNG 就躺在 output/screenshots 裡——沒有任何一張是零位元組，每張介於 1796 至 3505 位元組。
# 保留在其中一張旁邊的 wincap 日誌寫著上方那三行。
#
# 照片拍到了。它 96.2% 是黑的，於是 capture_with_wincap 結尾的 5000 位元組門檻否決了它，本腳本
# 結束碼為 1，而呼叫端把它讀成「沒有影像」。之後同一支 app、同一個 788x649 視窗量到 92.1%
# 非黑；兩者差異證明第一張不可用，但仍須搭配 renderer、bridge 與 capture log 才能判定原因。

set -euo pipefail

script_dir="${0:a:h}"
output_dir="$script_dir/output/screenshots"
wincap_source="$script_dir/wincap.cpp"
wincap_exe="$script_dir/helper/bin/wincap.exe"
wincap_projection="$script_dir/.compile-work/wincap-cppwinrt"

# ─────────────────────────────────────────────────────────────────────────────
# 平台 / Platform
# ─────────────────────────────────────────────────────────────────────────────
#
# 偵測一次、存成一個名字，之後每個分支都問這個名字。
#
# 先前這個檔案沒有偵測，它**假設**自己在 Windows 上：整支腳本建立在 gdigrab 與 cygpath 之上。
# 那個假設在 macOS 上以最糟的方式破掉——ffmpeg 印出 `Unknown input format: 'gdigrab'`，然後
# **以 0 結束**。實測：`zsh testapp/screenshot.zsh -d 1 -w "P28 hit testing" probe-macos` 印出
# 那三行錯誤、回報成功、沒有產生任何檔案，而 test_common.zsh 的六個呼叫點都帶著 `|| true`，
# 於是 `test.zsh P28 --macos` 跑完後 output/screenshots 是空的，終端機上卻寫著
# 「final screenshot follows」。
#
# 所以未知平台在這裡**硬性失敗**，而不是往下掉進 Windows 路徑。少了這一段，一台沒有 gdigrab
# 的機器得到的是「成功但沒有圖」，而那要靠人去看目錄才會發現。
#
# Detected once, given a name, and asked by name from then on.
#
# This file previously did no detection and **assumed** Windows: the whole script is built on
# gdigrab and cygpath. On macOS that assumption broke in the worst available way -- ffmpeg printed
# `Unknown input format: 'gdigrab'` and then **exited 0**. Measured: the command above printed
# three error lines, reported success, and produced no file; all six call sites in
# test_common.zsh pass `|| true`, so after `test.zsh P28 --macos` the screenshots directory was
# empty while the terminal said "final screenshot follows".
#
# So an unknown platform **fails hard** here rather than falling through into the Windows path.
# Without this, a machine without gdigrab gets "succeeded, no picture", which is found only by a
# person looking in a directory.
case "$(uname -s)" in
    Darwin)
        platform="macos"
        ;;
    MINGW*|MSYS*|CYGWIN*|Windows_NT)
        platform="windows"
        ;;
    Linux)
        # WSL 走的是 Windows 路徑：gdigrab 與 tasklist.exe 都是透過 interop 呼叫到 Windows 那側，
        # 拍的也是 Windows 的桌面。沒有 interop 的一般 Linux 兩者都沒有。
        # WSL takes the Windows path: gdigrab and tasklist.exe both reach the Windows side through
        # interop, and what is photographed is the Windows desktop. Plain Linux has neither.
        if grep -qi microsoft /proc/version 2>/dev/null; then
            platform="windows"
        else
            platform="linux"
        fi
        ;;
    *)
        platform="unknown"
        ;;
esac

windows_path() {
    if command -v cygpath >/dev/null 2>&1; then
        cygpath -w "$1"
        return
    fi

    case "$1" in
        /?/*)
            local drive rest
            drive="$(printf '%s' "$1" | cut -c 2 | tr '[:lower:]' '[:upper:]')"
            rest="$(printf '%s' "$1" | cut -c 4- | tr '/' '\\')"
            printf '%s:\\%s\n' "$drive" "$rest"
            ;;
        *)
            printf '%s\n' "$1"
            ;;
    esac
}

usage() {
    printf '%s\n' \
        "Usage: screenshot.zsh [-d <seconds>] [-w <window title>] [<label>]" \
        "用法：screenshot.zsh [-d <秒數>] [-w <視窗標題>] [<標籤>]" \
        "" \
        "  -d  Wait this many seconds before capturing (default 0)." \
        "  -d  擷取前先等待的秒數（預設 0）。" \
        "  -w  Capture this window directly with wincap (priority 1)," \
        "      whatever is in front of it. If wincap cannot capture it," \
        "      this command fails instead of substituting the desktop." \
        "  -w  直接擷取此視窗（優先序 1），不受前方遮擋影響。若無法擷取該視窗，" \
        "      指令會失敗，不會用桌面截圖替代。" \
        "" \
        "macOS: -w matches a window title, and falls back to the name of the" \
        "       program that owns it, because macOS returns an empty title to" \
        "       any process without Screen Recording permission. Which one" \
        "       matched is printed. Capture needs that permission; without it" \
        "       nothing is written and the exit code is 1. A sleeping display defeats" \
        "       window capture entirely, so a fallback to the whole screen is a signal." \
        "macOS：-w 先比對視窗標題，比不到時改以擁有該視窗的程式名稱比對——未取得" \
        "       「螢幕錄製」權限的行程讀到的標題一律為空。實際以哪一種比中會被印出。" \
        "       擷取本身需要該權限；沒有時不會產生檔案，結束碼為 1。" \
        "" \
        "Exit codes 結束碼:" \
        "  0  an image was written and it has content 已寫出影像且有內容" \
        "  1  no image was written 沒有寫出任何影像" \
        "  3  this host has no capture path 本主機沒有擷取路徑" \
        "  4  an image WAS written and then rejected on content; it is kept," \
        "     and the non-black fraction is printed with it" \
        "  4  影像已寫出，之後才因內容被否決；檔案保留，並一併印出非黑像素比例" \
        "" \
        "Example 範例:" \
        "  zsh testapp/screenshot.zsh -d 15 -w 'P6 stream player' p6-960x540"
}

delay=0
label="screen"
window=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        -d)
            if [ "$#" -lt 2 ]; then
                usage >&2
                exit 64
            fi
            delay="$2"
            shift 2
            ;;
        -w)
            if [ "$#" -lt 2 ]; then
                usage >&2
                exit 64
            fi
            window="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            label="$1"
            shift
            ;;
    esac
done

mkdir -p "$output_dir"

# ─────────────────────────────────────────────────────────────────────────────
# macOS
# ─────────────────────────────────────────────────────────────────────────────
#
# 為什麼 macOS 自成一段，而不是與下方共用流程
#
# 兩邊唯一相同的只有輸出檔名。列出視窗、把視窗帶到前景、擷取本身、以及失敗時的表現，四件事
# 都不一樣，其中最後一件差最多：gdigrab 找不到視窗時結束碼是 **0**，而 screencapture 失敗時
# 結束碼是 **1 且不留下任何檔案**（兩者皆實測）。把它們折進同一組條件式，會讓下方關於 BitBlt、
# AppActivate 與 WSLg 的註解看起來像是也適用於此，而它們一條都不適用。
#
# Why macOS is a self-contained section rather than sharing the flow below.
#
# The only thing the two share is the name of the output file. Listing windows, raising one, the
# capture itself, and how failure presents all differ -- the last most of all: gdigrab exits **0**
# when it cannot find the window, while screencapture exits **1 and leaves no file** (both
# measured). Folding them into one branch would make the notes below about BitBlt, AppActivate
# and WSLg read as though they applied here, and not one of them does.
if [ "$platform" = "macos" ]; then
    timestamp="$(date +%Y%m%d-%H%M%S)"
    target="$output_dir/$label-$timestamp.png"

    # screencapture 自己會等，因此既不需要 sleep，也不需要 Windows 路徑那種丟棄影格的做法。
    # screencapture waits by itself, so neither a sleep nor the Windows path's discarded frames
    # are needed here.
    #
    # 用陣列而不是字串：zsh 不對 `$var` 做字語分割，`-T 5` 會以**一個**參數送進去，而
    # screencapture 對此的反應是把整串當成檔名。
    # An array rather than a string: zsh does not word-split `$var`, so `-T 5` would arrive as a
    # single argument, which screencapture treats as a file name.
    wait_args=()
    if [ "$delay" -gt 0 ]; then
        wait_args=(-T "$delay")
    fi

    # 視窗清單來自 CGWindowListCopyWindowInfo，經 osascript 的 ObjC 橋接呼叫——不必編譯任何
    # 東西、不必安裝額外工具、也不需要輔助使用權限。
    #
    # 但**視窗標題是否讀得到，取決於呼叫端行程的「螢幕錄製」權限**（macOS 10.15 起）。這一點
    # 在同一台機器上量到兩種相反的結果：在未取得權限的終端機裡，列出的 28 個視窗 kCGWindowName
    # 全部是空字串；在另一個已取得權限的終端機裡，26 個視窗有 22 個標題讀得到。kCGWindowOwnerName
    # 兩邊都有值。
    #
    # 因此 -w 先比標題、比不到再比擁有該視窗的程式名稱，而**用哪一種比中會被印出**——程式名稱
    # 只能指認「哪個 app」，不能指認「它的哪一個視窗」，兩者能證明的事情不同。
    #
    # The window list comes from CGWindowListCopyWindowInfo through osascript's ObjC bridge:
    # nothing to compile, nothing to install, and no accessibility permission needed.
    #
    # But **whether a window title is readable depends on the calling process's Screen Recording
    # permission** (macOS 10.15 onwards), and the two possible answers were both measured on this
    # machine: from a terminal without the permission, all 28 listed windows had an empty
    # kCGWindowName; from another terminal that had it, 22 of 26 titles were readable.
    # kCGWindowOwnerName was present in both.
    #
    # So -w matches the title first and the owning program's name second, and **which one matched
    # is printed** -- a program name identifies which app, not which of its windows, and the two
    # support different conclusions.
    mac_windows() {
        osascript -l JavaScript <<'JXA'
ObjC.import('CoreGraphics');
// castRefToObject 是必要的：CGWindowListCopyWindowInfo 回傳 CFArrayRef，JXA 不會自動橋接它，
// 直接 deepUnwrap 得到的是 undefined——而 undefined 傳到 shell 端，看起來與「一個視窗都沒開」
// 完全一樣。實測過：少了這個轉換，輸出是空的而結束碼是 0。
// The cast is required: the CFArrayRef is not bridged automatically and deepUnwrap returns
// undefined, which reaches the shell looking exactly like "no windows are open". Measured:
// without the cast the output is empty and the exit code is 0.
var list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0)));
// 分隔字元寫成 fromCharCode 而不是字面值：US 是控制字元，貼在原始碼裡看不見，而看不見的
// 分隔字元被誰不小心刪掉時，沒有任何東西會報錯。
// The separator is written as fromCharCode rather than a literal: US is a control character,
// invisible in source, and nothing reports it when an invisible separator is deleted by accident.
var SEP = String.fromCharCode(31);
var out = [];
for (var i = 0; i < list.length; i++) {
    var w = list[i], b = w.kCGWindowBounds || {};
    // 選單列、Dock 與各種浮層一樣有名字、有大小，因此不濾掉的話會比中它們——那會得到一張拍到
    // Dock 的圖，而不是一次失敗。但這裡原本的條件是 `layer !== 0`，而那會濾掉一個「應用程式自己
    // 的浮動視窗」：P37 的視窗位於 layer 3，**正是因為 `.topmost()` 生效了**。於是「唯一以視窗層級
    // 為主題的那支 app」，成了這個擷取工具唯一拍不到的 app——而它的執行會靜默退回整螢幕擷取，看起來
    // 像是成功。
    //
    // 改以「擁有者」為準：只接受由我們要求的那個行程所擁有的視窗，該視窗在哪一層都可以。系統的浮層
    // 屬於別的行程，因此仍然被排除。
    //
    // The menu bar, the Dock and assorted overlays have names and sizes too, so without a filter
    // they match -- yielding a photograph of the Dock rather than a failure. But the condition
    // here was `layer !== 0`, which also filters out an application's own floating window: P37's
    // window sits at layer 3 *because* `.topmost()` worked. So the one app whose subject is its
    // window level was the one app this helper could never capture, and its runs fell back to a
    // whole-screen grab silently -- which looks like success.
    //
    // Owner rather than layer: accept a window owned by the process we asked for, whatever layer
    // it is on. The system's overlays belong to other processes and are still excluded.
    if (w.kCGWindowLayer < 0) continue;
    if (b.Width < 100 || b.Height < 100) continue;
    out.push([w.kCGWindowNumber, w.kCGWindowOwnerName || '', w.kCGWindowName || '',
              Math.round(b.X), Math.round(b.Y), Math.round(b.Width), Math.round(b.Height),
              w.kCGWindowOwnerPID].join(SEP));
}
out.join('\n');
JXA
    }

    # 欄位以 US（八進位 \037）分隔，不是 tab 也不是逗號：視窗標題是任意字串，裡面可以有 tab、
    # 逗號與引號，而這三個字元在任何一種「自己切欄位」的做法裡都會安靜地把欄位切錯位。
    # Fields separated by US (octal \037) rather than tab or comma: a window title is an arbitrary
    # string and may contain tabs, commas and quotes, each of which silently shifts fields in any
    # hand-rolled split.
    #
    # 標題的比對優先於程式名稱，而且是看完整份清單才決定——單趟即決無法「偏好標題」，因為
    # 標題可能出現在比較後面的一列。
    # Titles are preferred over program names across the whole list rather than decided in one
    # pass, because a title match may appear on a later row than a name match.
    mac_resolve() {
        mac_windows | awk -F'\037' -v want="$1" '
            NF >= 8 {
                if ($3 != "" && index($3, want) && by_title == "") { by_title = $0 }
                else if (index($2, want) && by_owner == "") { by_owner = $0 }
            }
            END {
                if (by_title != "") print by_title "\037title"
                else if (by_owner != "") print by_owner "\037owner"
            }
        '
    }

    mac_field() { printf '%s' "$1" | awk -F'\037' -v n="$2" '{ print $n }'; }

    # macOS 的 stat 沒有 -c。下方 Windows 路徑用的是 `stat -c%s ... || echo 0`，在這裡會走進
    # `|| echo 0`——於是每一張成功的截圖都會被判定為「太小」而觸發回退。
    # macOS's stat has no -c. The Windows path below uses `stat -c%s ... || echo 0`, which here
    # takes the `|| echo 0` branch, so every successful capture would be judged too small and
    # fall back.
    mac_size() { stat -f%z "$1" 2>/dev/null || echo 0; }

    # 螢幕錄製權限缺席時**兩級都會失敗**，因為兩級都要讀畫面。所以這段只印一次，而且講的是
    # 怎麼修，不是重複「擷取失敗」。
    # Without Screen Recording permission **both priorities fail**, since both read the screen.
    # So this is printed once and says what to do, rather than repeating "capture failed".
    mac_no_image_hint() {
        printf '!! screenshot.zsh: screencapture 沒有產生任何影像。\n' >&2
        printf '!! 在 macOS 上這通常是「螢幕錄製」權限：系統設定 > 隱私權與安全性 >\n' >&2
        printf '!! 螢幕與系統音訊錄製，勾選實際執行本腳本的那個程式（終端機、iTerm 或編輯器）。\n' >&2
        printf '!! 勾選後通常立刻生效，不需要重開終端機——screencapture 每次都是新的子行程，\n' >&2
        printf '!! 讀的是當下的權限狀態（實測：授權後未重啟即可擷取）。仍然失敗時才重開它。\n' >&2
        printf '!! 另外兩種會得到同一則訊息的情況：螢幕被鎖定，以及**顯示器休眠**——後者連整個\n' >&2
        printf '!! 螢幕都拍得到，只是拍回來一張全黑的圖，而視窗擷取則是直接失敗。\n' >&2
        printf '!! screencapture produced no image at all.\n' >&2
        printf '!! On macOS this is usually Screen Recording permission: System Settings >\n' >&2
        printf '!! Privacy & Security > Screen & System Audio Recording, tick the program that\n' >&2
        printf '!! actually runs this script (Terminal, iTerm, or the editor).\n' >&2
        printf '!! That usually takes effect at once and needs no restart -- screencapture is a\n' >&2
        printf '!! fresh subprocess each time and reads the current permission state (measured:\n' >&2
        printf '!! captures worked after the grant with nothing restarted). Restart it only if\n' >&2
        printf '!! this persists.\n' >&2
        printf '!! Two other conditions give the same message: a locked screen, and a **sleeping\n' >&2
        printf '!! display** -- the latter still photographs the whole screen, returning a black\n' >&2
        printf '!! frame, while window capture fails outright.\n' >&2
    }

    captured_from=""
    resolved=""
    if [ -n "$window" ]; then
        # A cold GTK launch may not have a window after the caller's first second.
        # GTK 冷啟動在呼叫端等候一秒後仍可能尚未建立視窗。
        for attempt in {1..40}; do
            resolved="$(mac_resolve "$window" || true)"
            [ -n "$resolved" ] && break
            sleep 0.25
        done
        if [ -z "$resolved" ]; then
            printf '!! screenshot.zsh: 優先序 1 略過——沒有任何視窗的標題或程式名稱包含\n' >&2
            printf '!!「%s」。改用優先序 2（整個螢幕），該圖僅在此視窗位於最上層時才會包含它。\n' "$window" >&2
            printf '!! priority 1 skipped -- no window whose title or owning program name\n' >&2
            printf '!! contains "%s" is open. Using priority 2, the whole screen, which shows\n' "$window" >&2
            printf '!! that window only if it is in front.\n' >&2
        else
            window_id="$(mac_field "$resolved" 1)"
            window_owner="$(mac_field "$resolved" 2)"
            window_title="$(mac_field "$resolved" 3)"
            matched_by="$(mac_field "$resolved" 9)"
            if [ "$matched_by" = "owner" ]; then
                printf 'matched the owning program "%s", not a window title\n' "$window_owner" >&2
                printf '（比中的是程式名稱「%s」而非視窗標題；未取得螢幕錄製權限時標題為空）\n' "$window_owner" >&2
            else
                printf 'resolved window title to "%s"\n' "$window_title" >&2
            fi
            # -l 直接讀該視窗本身，被別的視窗蓋住也照樣拍得到——這與 Windows 的優先序 1 語意
            # 相同，而在 macOS 上它不需要先把視窗帶到前景。
            #
            # 但它不是完全不受畫面狀態影響：**顯示器休眠時，-l 對每一個視窗都失敗**，包含當下
            # 最前景的那一個。實測：整螢幕擷取仍以 0 結束並回來一張全黑的圖，而同一時刻對本行程
            # 與對終端機自己的視窗各試一次 -l，兩次都是 could not create image from window。
            # 因此「回退成整個螢幕」在呼叫端應視為訊號，而不只是次好結果。
            #
            # -l reads the window itself and captures it even when other windows cover it -- the
            # same meaning as the Windows priority 1, and here it needs no raise.
            #
            # It is not indifferent to the state of the display, though: **while the display
            # sleeps, -l fails for every window**, the frontmost included. Measured: a whole-screen
            # capture still exited 0 and returned a black frame while, at the same moment, -l on
            # this process's window and on the terminal's own both answered could not create image
            # from window. So a caller should read a fallback to the whole screen as a signal
            # rather than merely a lesser result.
            #
            # -o 去掉視窗陰影：陰影是一圈半透明邊框，留著會讓兩張圖的像素邊界對不齊。
            # -o drops the window shadow, a translucent border that otherwise misaligns the pixel
            # edges between two captures.
            for render_attempt in {1..20}; do
                screencapture -x -o -l "$window_id" "${wait_args[@]}" "$target" 2>/dev/null || true
                if [[ "$label" != *-1s ]] || zsh "$script_dir/test_support/image_has_content.zsh" "$target"; then
                    break
                fi
                rm -f "$target"
                sleep 0.5
            done
            if [ -f "$target" ] && [ "$(mac_size "$target")" -gt 5000 ]; then
                captured_from="priority 1: window $window_id (\"${window_title:-$window_owner}\")"
            else
                rm -f "$target"
                printf '!! screenshot.zsh: 優先序 1 失敗——無法擷取視窗 %s。改用優先序 2\n' "$window_id" >&2
                printf '!!（整個螢幕），該圖僅在此視窗位於最上層時才會包含它。\n' >&2
                printf '!! priority 1 failed -- window %s could not be captured. Falling back to\n' "$window_id" >&2
                printf '!! priority 2, the whole screen, which shows it only if it is in front.\n' >&2
            fi
        fi
    fi

    if [ -z "$captured_from" ]; then
        if [[ -n "$window" && "$label" == *-1s ]]; then
            print -u2 "!! initial window content unavailable / 尚未取得初始視窗內容"
            exit 1
        fi
        if [ -n "$resolved" ]; then
            # 帶到前景只有優先序 2 需要：它拍的是螢幕，視窗不在最上層就等於拍到別的東西，而
            # 那張圖一樣是有效的 PNG、結束碼一樣是 0。這正是本檔開頭記載的那個「拍到鎖定畫面
            # 卻回報成功」的形狀。
            # Raising is needed only by priority 2: it photographs the screen, so a window that is
            # not on top means photographing something else -- still a valid PNG, still a zero
            # exit code. That is the shape this file's header records as a capture of the lock
            # screen reported as a success.
            #
            # System Events 需要「輔助使用」權限，它與「螢幕錄製」是兩個不同的權限，可能只給了
            # 其中一個。因此這裡不假設它會成功，失敗就說出來。
            # System Events needs Accessibility permission, a different permission from Screen
            # Recording that may be granted alone. So success is not assumed, and failure is said
            # out loud.
            window_pid="$(mac_field "$resolved" 8)"
            if ! osascript -e "tell application \"System Events\" to set frontmost of (first application process whose unix id is $window_pid) to true" >/dev/null 2>&1; then
                printf '!! screenshot.zsh: 亦無法將該視窗帶到前景（需要「輔助使用」權限）。\n' >&2
                printf '!! 以下截圖拍到的是當時螢幕上的其他內容。\n' >&2
                printf '!! could not bring the window to the front either (needs Accessibility\n' >&2
                printf '!! permission). The capture below is of whatever was on screen instead.\n' >&2
            fi
        fi
        screencapture -x "${wait_args[@]}" "$target" 2>/dev/null || true
        if [ -n "$window" ]; then
            captured_from="priority 2: screen (window capture failed)"
        else
            # 未指定 -w，因此整個螢幕正是所要求的目標而非回退。
            # No -w was given, so the whole screen is what was asked for rather than a fallback.
            captured_from="screen"
        fi
    fi

    # 沒有檔案就不要印出檔名。印一個不存在的路徑再以 0 結束，正是本檔通篇在防的那種「看起來
    # 成功」——而在 macOS 上它特別容易發生，因為權限被拒時 screencapture 什麼都不留下。
    # No file, no file name. Printing a path that does not exist and exiting 0 is exactly the
    # looks-like-success this file guards against throughout, and on macOS it is especially easy
    # to hit, because a denied permission leaves screencapture with nothing to leave behind.
    if [ ! -f "$target" ]; then
        mac_no_image_hint
        exit 1
    fi

    printf '%s\n' "$target"
    printf 'captured from %s\n' "$captured_from"
    exit 0
fi

# ─────────────────────────────────────────────────────────────────────────────
# 既不是 macOS 也不是 Windows / Neither macOS nor Windows
# ─────────────────────────────────────────────────────────────────────────────
#
# 以下全部依賴 Windows capture 工具：指定 -w 時使用 wincap/WGC，未指定 -w 時使用
# gdigrab 桌面擷取。一般 Linux 沒有這兩條路徑，因此直接停住並說明原因。
# Everything below depends on Windows capture tooling: wincap/WGC for -w,
# and gdigrab desktop capture when -w is omitted. Plain Linux has neither path,
# so this stops here and says why.
if [ "$platform" != "windows" ]; then
    printf '!! screenshot.zsh: 本平台（uname -s = %s）沒有擷取路徑。\n' "$(uname -s)" >&2
    printf '!! 目前支援 macOS（screencapture）與 Windows／WSL（ffmpeg gdigrab）。\n' >&2
    printf '!! 沒有產生任何檔案。\n' >&2
    printf '!! no capture path on this platform (uname -s = %s).\n' "$(uname -s)" >&2
    printf '!! Supported: macOS via screencapture, Windows and WSL via wincap/gdigrab.\n' >&2
    printf '!! No file was produced.\n' >&2
    exit 3
fi

grab() {
    ffmpeg -hide_banner -loglevel error -f gdigrab -framerate 1 -i desktop "$@"
}

ensure_wincap() {
    if [ ! -f "$wincap_source" ]; then
        printf '!! screenshot.zsh: wincap source is missing: %s\n' "$wincap_source" >&2
        return 1
    fi

    if [ ! -x "$wincap_exe" ] || [ "$wincap_source" -nt "$wincap_exe" ]; then
        mkdir -p "$script_dir/helper/bin"
        mkdir -p "$wincap_projection"
        printf 'building wincap helper: %s\n' "$wincap_exe" >&2
        local sdk_root='C:/Program Files (x86)/Windows Kits/10'
        # 10.0.22621.0 where it is installed (this machine), otherwise the newest
        # SDK that has both cppwinrt.exe and Windows.winmd. The CI runner has
        # 10.0.26100.0 only, so a fixed 22621 left every Windows capture failing
        # with "no such file or directory: ...10.0.22621.0/x64/cppwinrt.exe"
        # (run 43685046606, 2026-11-15).
        # 已安裝 10.0.22621.0 時用它(這台機器),否則用同時具備 cppwinrt.exe 與 Windows.winmd 的最新 SDK。CI runner 只有
        # 10.0.26100.0,固定 22621 讓每張 Windows 擷圖都以「no such file or directory: ...10.0.22621.0/x64/cppwinrt.exe」
        # 失敗(run 43685046606,2026-11-15)。
        local sdk_version='10.0.22621.0' candidate
        if [ ! -f "$sdk_root/bin/$sdk_version/x64/cppwinrt.exe" ]; then
            sdk_version=''
            for candidate in "$sdk_root"/bin/10.*(N/On); do
                candidate="${candidate:t}"
                if [ -f "$sdk_root/bin/$candidate/x64/cppwinrt.exe" ] \
                    && [ -f "$sdk_root/UnionMetadata/$candidate/Windows.winmd" ]; then
                    sdk_version="$candidate"
                    break
                fi
            done
            if [ -z "$sdk_version" ]; then
                printf '!! screenshot.zsh: no Windows SDK with cppwinrt.exe and Windows.winmd under %s\n' "$sdk_root" >&2
                return 1
            fi
            printf 'wincap: using Windows SDK %s\n' "$sdk_version" >&2
        fi
        local cppwinrt="$sdk_root/bin/$sdk_version/x64/cppwinrt.exe"
        local winmd="$sdk_root/UnionMetadata/$sdk_version/Windows.winmd"
        if [ ! -f "$wincap_projection/winrt/Windows.Graphics.Capture.h" ]; then
            if ! "$cppwinrt" -input "$winmd" -output "$wincap_projection"; then
                printf '!! screenshot.zsh: failed to generate C++/WinRT projection\n' >&2
                return 1
            fi
        fi
        # A clang new enough for the MSVC STL. MSVC 14.52's STL stops clang before 22
        # with STL1000, and on the CI runner the clang++ on PATH is Swift 6.4.2's 21.1.6:
        # run 44625530908 failed every Windows capture there. Visual Studio ships its
        # own clang (22.1.3 with 14.52), used when PATH's is older.
        # 一個夠新、MSVC STL 接受的 clang。MSVC 14.52 的 STL 以 STL1000 擋下 22 以前的 clang,而 CI runner 上 PATH 裡的
        # clang++ 是 Swift 6.4.2 的 21.1.6:run 44625530908 因此每張 Windows 擷圖都失敗。Visual Studio 自帶 clang(配 14.52 的是
        # 22.1.3),PATH 裡的較舊時改用它。
        local cxx=clang++ cxx_major vs_root vs_cxx
        cxx_major="$(clang++ --version 2>/dev/null | sed -n 's/.*clang version \([0-9][0-9]*\)\..*/\1/p' | head -n 1)"
        if [ "${cxx_major:-0}" -lt 22 ]; then
            vs_root="$("/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe" -latest -products '*' \
                -property installationPath 2>/dev/null | tr -d '\r' | head -n 1)"
            vs_cxx="$(cygpath -u "$vs_root" 2>/dev/null)/VC/Tools/Llvm/x64/bin/clang++.exe"
            if [ -n "$vs_root" ] && [ -x "$vs_cxx" ]; then
                cxx="$vs_cxx"
            fi
            printf 'wincap: clang++ on PATH is %s; compiling with %s\n' "${cxx_major:-unknown}" "$cxx" >&2
        fi
        if ! "$cxx" -std=c++20 -O2 -Wno-nontrivial-memcall -DUNICODE -D_UNICODE \
            -I "$wincap_projection" "$wincap_source" -o "$wincap_exe" \
            -ld3d11 -ldxgi -lruntimeobject -lwindowsapp -lole32 -luser32 -lgdi32 -ldwmapi; then
            printf '!! screenshot.zsh: failed to build wincap helper\n' >&2
            return 1
        fi
        if [ ! -f "$wincap_exe" ]; then
            printf '!! screenshot.zsh: clang++ reported success but did not produce %s\n' "$wincap_exe" >&2
            return 1
        fi
    fi
}

# Announces "an image WAS written and then rejected on content", and says by how
# much.
#
# The fraction is NOT recomputed here. wincap already measured it, pixel by
# pixel, and printed it into the log that sits beside the capture:
#
#     PrintWindow: true  non-black: 19922/511412 (3.8%)
#
# The fraction proves that the image has no usable window content. It does not,
# by itself, distinguish application rendering from a stale WSLg bridge or a
# capture-API limitation; the capture method and renderer log provide that
# context.
#
# The log is deliberately left on disk here, unlike every other failure path in
# capture_with_wincap: on those the message IS the whole evidence, whereas here
# a PNG survives and the log is the only thing that explains what is in it.
#
# The last line is one line on purpose, and carries the phrase, the fraction and
# the path together, because sweep_drive.zsh reads this through `tail -1`.
#
# 宣告「影像**已**寫出，之後才因內容被否決」，並說出差多少。
#
# 該比例並非在此重新計算。wincap 早已逐像素量過，並印進了擷取檔旁邊的那份日誌（如上行）。
#
# 該比例能證明影像沒有可用的視窗內容，但不能單獨區分 app 繪製、過期的 WSLg bridge 或 capture API
# 限制；判讀時必須連同 capture method 與 renderer log。
#
# 此處刻意把日誌留在磁碟上，與 capture_with_wincap 其他每一條失敗路徑不同：在那些路徑上，訊息本身
# 就是全部的證據；而在這裡有一張 PNG 存活下來，日誌是唯一能說明它內容為何的東西。
#
# 最後一行刻意寫成單獨一行，且把關鍵字、比例與路徑放在一起，因為 sweep_drive.zsh 是以 `tail -1`
# 讀取它的。
wincap_reject() {
    local log="$1" reason="$2"
    local fraction

    fraction="$(grep -m1 -o 'non-black: .*' "$log" 2>/dev/null || true)"
    if [ -z "$fraction" ]; then
        fraction="non-black: unmeasured (no wincap log at $log)"
    fi

    printf '!! screenshot.zsh：影像已寫出，之後才因內容被否決（%s）。這不是「沒有影像」。\n' "$reason" >&2
    printf '!! screenshot.zsh: image written but rejected on content (%s): %s -- kept at %s\n' \
        "$reason" "$fraction" "$target" >&2
}

capture_with_wincap() {
    local title="$1"
    local bmp="${target:r}-wincap.bmp"
    local log="${target:r}-wincap.log"
    local rc=0

    ensure_wincap || return 1

    if "$wincap_exe" "$title" "$(windows_path "$bmp")" > "$log" 2>&1; then
        rc=0
    else
        rc=$?
    fi

    if [ -s "$log" ]; then
        sed 's/^/wincap: /' "$log" >&2
    fi

    if [ ! -f "$bmp" ] || [ "$(stat -c%s "$bmp" 2>/dev/null || echo 0)" -le 54 ]; then
        if [ "$rc" -ne 0 ]; then
            printf '!! screenshot.zsh: wincap failed before producing a diagnostic BMP\n' >&2
        else
            printf '!! screenshot.zsh: wincap returned success but produced no usable BMP\n' >&2
        fi
        [ -f "$bmp" ] && rm -- "$bmp"
        [ -f "$log" ] && rm -- "$log"
        return 1
    fi

    if ! ffmpeg -hide_banner -loglevel error -y -i "$bmp" "$target" </dev/null; then
        printf '!! screenshot.zsh: failed to convert wincap BMP to PNG\n' >&2
        [ -f "$bmp" ] && rm -- "$bmp"
        [ -f "$log" ] && rm -- "$log"
        return 1
    fi

    [ -f "$bmp" ] && rm -- "$bmp"

    # The log is KEPT on success, and that is the change. It holds the line
    #
    #     wincap: size: 928x743  exstyle: 0x200000
    #
    # and the exstyle is the only thing that says whether the window was
    # composited by Direct Composition (`WS_EX_NOREDIRECTIONBITMAP`, 0x200000)
    # or an ordinary redirected one (0x100). Deleting it on success threw that
    # away exactly when the capture worked -- so a successful DComp capture left
    # no evidence that it had been a DComp capture at all.
    #
    # That is not hypothetical. The claim that PrintWindow captures a DComp
    # window at 93.0% non-black is recorded in three documents and rests on one
    # unlogged run; the two candidate PNGs from that session are 928x743 and
    # 92.9% non-black *both*, so nothing in the images distinguishes the DComp
    # arm from the control. The decision in `todo.md` about making `-GPU 2` the
    # default cannot be made on evidence that deletes itself.
    #
    # Kept only on success. Every failure path above still removes it, because
    # there the message has already been printed to stderr and the file would be
    # a duplicate.
    #
    # 日誌在成功時會被**保留**，而這正是本次的改動。它記載著上方那一行，而其中的 exstyle 是唯一
    # 能說明「該視窗是否由 Direct Composition 合成」的東西
    # （`WS_EX_NOREDIRECTIONBITMAP`，0x200000；一般重導視窗則為 0x100）。在成功時刪除它，等於
    # 恰好在擷取成功的那一刻把證據丟掉——於是一次成功的 DComp 擷取，完全不會留下「它曾是 DComp
    # 擷取」的任何憑據。
    #
    # 這並非假設。「PrintWindow 能以 93.0% 非黑像素擷取 DComp 視窗」這個說法被記在三份文件中，
    # 卻只依據一次未留日誌的執行；那次的兩張候選 PNG **都是** 928x743、92.9% 非黑，因此影像本身
    # 無法區分 DComp 那一組與對照組。`todo.md` 中「是否讓 `-GPU 2` 成為預設」的決定，不可能建立
    # 在一份會自我刪除的證據上。
    #
    # 僅在成功時保留。上方每一條失敗路徑仍會移除它，因為在那裡訊息已印往 stderr，該檔案只會是重複。
    # Everything from here down happens AFTER the PNG has been written, so
    # nothing below is a "no image" condition. Both remaining rejections judge
    # the CONTENT of a file that exists, and both return 4 rather than 1.
    #
    # This block used to be two lines: `rm` the log, print "wincap produced
    # diagnostic image but reported capture failure", `return 1`; then a bare
    # `[ -f "$target" ] && [ size -gt 5000 ]` whose failure said nothing at all.
    # The bare test is what fired on 2026-09-07 -- a 3505-byte PNG of a 96.2%
    # black window -- and because it returned 1 silently, the caller printed
    # "no matching window could be captured" about a window it had photographed.
    #
    # 從這裡往下的每一件事都發生在 PNG 已經寫出之後，因此以下沒有任何一項是「沒有影像」。剩下的
    # 兩種否決判斷的都是一個確實存在之檔案的**內容**，兩者都回傳 4 而非 1。
    #
    # 本區塊原本是兩段：刪掉日誌、印出「wincap produced diagnostic image but reported capture
    # failure」、回傳 1；再加上一行光禿禿的 `[ -f "$target" ] && [ size -gt 5000 ]`，失敗時什麼
    # 也不說。2026-09-07 觸發的正是那一行光禿禿的判斷——一張 3505 位元組、視窗 96.2% 全黑的
    # PNG——而由於它靜默地回傳 1，呼叫端便對一個它明明已經拍下的視窗印出「找不到可擷取的視窗」。
    if [ ! -f "$target" ]; then
        printf '!! screenshot.zsh: ffmpeg reported success but no PNG is on disk: %s\n' "$target" >&2
        [ -f "$log" ] && rm -- "$log"
        return 1
    fi

    if [ "$rc" -ne 0 ]; then
        wincap_reject "$log" "wincap exited $rc"
        return 4
    fi

    local png_bytes
    png_bytes="$(stat -c%s "$target" 2>/dev/null || echo 0)"
    # The byte floor stood in for "the window was black" before wincap judged the
    # non-black share itself (wincap.cpp: "below the 2% minimum"), so reaching here
    # means the content already passed. The floor alone rejected good pictures that
    # simply compress well -- P95's few flat colours made a 4531-byte PNG of a window
    # 88.8% non-black, and the run read rc 7, "nothing was verified" (2026-10-20). So
    # the floor applies only when wincap's log does not show at least 2% non-black.
    # 位元組下限原本是「視窗是黑的」的替代判斷，那是在 wincap 自己判斷非黑比例之前(wincap.cpp:低於 2%
    # 的門檻就會失敗),走到這裡代表內容已經通過。單靠下限會否決只是壓縮得好的正常照片——P95 只有幾種純色，一張 88.8% 非黑的
    # 視窗截圖只有 4531 位元組，結果該次執行讀成 rc 7、「什麼都沒驗證到」(2026-10-20)。因此只有在 wincap 的紀錄沒有顯示
    # 至少 2% 非黑時，才套用這個下限。
    local share=0
    if [ -f "$log" ]; then
        share="$(grep -aoE 'non-black: [0-9]+/[0-9]+ \(([0-9.]+)%\)' "$log" | tail -1 \
            | sed -E 's/.*\(([0-9]+)(\.[0-9]+)?%\)/\1/' || true)"
    fi
    if [ "$png_bytes" -le 5000 ] && [ "${share:-0}" -lt 2 ]; then
        wincap_reject "$log" "the PNG is $png_bytes bytes, at or below the 5000-byte floor"
        return 4
    fi

    return 0
}

# In window mode the wait is a plain sleep, because Windows `-w` intentionally
# uses only wincap. In desktop mode, discarded gdigrab frames are the wait: one
# per second, decoded and thrown away.
# 視窗模式下等待就是 sleep，因為 Windows `-w` 刻意只使用 wincap。桌面模式下，丟棄的
# gdigrab 影格就是等待：每秒一張，解碼後直接丟掉。
if [ "$delay" -gt 0 ]; then
    if [ -n "$window" ]; then
        sleep "$delay"
    else
        grab -frames:v "$delay" -f null - </dev/null
    fi
fi

timestamp="$(date +%Y%m%d-%H%M%S)"
target="$output_dir/$label-$timestamp.png"

# With -w: the window itself through wincap/WGC, with no desktop
# fallback. Without -w: the composited desktop.
#
# The old Windows priority-1 path used gdigrab with `title=...`, which meant
# exact-title matching, BitBlt, and occasional hangs from this script. wincap is
# now the only window path on Windows/WSLg: it matches by substring, uses Windows
# Graphics Capture with a PrintWindow fallback, and rejects an all-black bitmap
# before this script converts the BMP to PNG.
#
# 指定 -w：透過 wincap/WGC 擷取視窗本身，不做 desktop fallback。未指定 -w：
# 擷取合成後的桌面。
#
# 舊的 Windows 優先序 1 使用 gdigrab 的 `title=...`，意味著 exact-title matching、BitBlt，
# 且從本腳本呼叫時偶爾會卡住。現在 Windows/WSLg 的唯一視窗路徑是 wincap：它以子字串比對、
# 使用 Windows Graphics Capture（失敗時回退 PrintWindow），並在本腳本將 BMP 轉成 PNG 前拒絕全黑 bitmap。
captured_from=""
if [ -n "$window" ]; then
    # The return code is kept, not collapsed to true/false. 4 means an image is
    # on disk and failed the content check; 1 means there is nothing to look at.
    # An `if capture_with_wincap` here would have thrown that away, and is
    # exactly how the two states came to share one message.
    # 保留回傳碼，不把它壓成 true/false。4 表示磁碟上有影像但未通過內容檢查；1 表示根本沒有東西
    # 可看。此處若寫成 `if capture_with_wincap` 就會把這個區別丟掉——那正是兩種狀態共用同一則訊息
    # 的成因。
    wincap_rc=0
    capture_with_wincap "$window" || wincap_rc=$?
    case "$wincap_rc" in
        0)
            captured_from="priority 1: wincap window \"$window\""
            ;;
        4)
            # wincap_reject has already printed the fraction and the path. No
            # "captured from" line is printed, because the capture is not
            # evidence about the window -- but the file is kept, because it is
            # evidence about this failed capture.
            # wincap_reject 已印出比例與路徑。此處不印 "captured from"，因為該擷取並非關於該視窗
            # 的證據——但檔案予以保留，作為這次擷取失敗的證據。
            exit 4
            ;;
        *)
            # Fail closed. A desktop capture is not evidence about the named window,
            # and silently substituting one caused false findings before.
            # 採 fail closed。桌面截圖不是指定視窗的證據，先前靜默替換成桌面截圖曾造成錯誤 finding。
            printf '!! screenshot.zsh: priority 1 failed -- no matching window could be captured by wincap.\n' >&2
            printf '!! No desktop fallback was used; retry with the correct window title or omit -w explicitly.\n' >&2
            printf '!! 優先序 1 失敗：wincap 無法擷取符合的視窗。未使用 desktop fallback；請修正視窗標題，或明確省略 -w。\n' >&2
            exit 1
            ;;
    esac
fi

if [ -z "$captured_from" ]; then
    grab -frames:v 1 -y "$target" </dev/null
    captured_from="desktop"
fi

printf '%s\n' "$target"
printf 'captured from %s\n' "$captured_from"
