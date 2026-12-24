#!/usr/bin/env zsh
# Drive and photograph the action files of some apps on Windows (WinUI) or on
# native Linux (GtkBackend under X11), one file at a time, for CI.
#
#   zsh testapp/sweep_desktop.zsh --windows P2 P8      actions/win/, WinUI builds
#   zsh testapp/sweep_desktop.zsh --windows-gtk4 P70  actions/win/ (-gtk4 twins first), -gtk4 builds
#   zsh testapp/sweep_desktop.zsh --linux P2 P8        actions/wsl/, GTK builds, $DISPLAY
#   zsh testapp/sweep_desktop.zsh --help
#
# Writes output/<windows|linux>-sweep.csv2 with the columns sweep_apple.zsh
# uses, one row per ACTION FILE. A row is `pass` when the app logged
# `-actionfile: replayed <file>`, a capture was written during the run, the
# file's `# expect: log-contains` line (if any) was met, and the run exited 0.
# Like sweep_apple.zsh it does not prove each click did what the file's header
# says; the capture is uploaded for that.
#
# Why two platforms in one script: test.zsh drives Linux only through wsl.exe
# from Windows, so on a Linux runner there is nothing to call. The replay is
# done by the app itself (XdotoolSynthesiser, Win32Synthesiser) once it is
# launched with `-actionfile <path>`, so --linux launches it directly with the
# environment test.zsh's WSL branch uses (GDK_BACKEND=x11, GTK_CSD=1) and
# photographs the root window with ImageMagick's `import`. --windows hands
# each file to test.zsh, which already does the Windows run end to end.
#
# The builds must be SCUI_DEBUG=1 (compile.zsh), or `-actionfile` is not
# compiled in and every row fails on `replay`.
#
# 為 CI 在 Windows(WinUI)或原生 Linux(X11 下的 GtkBackend)上，一次一份地驅動並拍攝部分 app 的動作檔。寫出
# output/<windows|linux>-sweep.csv2,欄位與 sweep_apple.zsh 相同，每份**動作檔**一列。app 記下
# `-actionfile: replayed <檔名>`、本次執行期間寫出擷圖、檔案的 `# expect: log-contains`(若有)達成、執行以 0 結束，
# 該列才是 `pass`。與 sweep_apple.zsh 一樣，它不證明每次點擊都達成檔頭所說的事；擷圖會上傳供檢視。為什麼一支腳本
# 兩個平台:test.zsh 只能從 Windows 經 wsl.exe 驅動 Linux,在 Linux runner 上沒有東西可呼叫。重放由 app 自己完成
# (XdotoolSynthesiser、Win32Synthesiser),只要以 `-actionfile <路徑>` 啟動它，所以 --linux 直接以 test.zsh WSL
# 分支用的環境(GDK_BACKEND=x11、GTK_CSD=1)啟動，再用 ImageMagick 的 `import` 拍 root 視窗。--windows 把每份檔案
# 交給 test.zsh,它本來就完整處理 Windows 的執行。建置必須是 SCUI_DEBUG=1(compile.zsh),否則 `-actionfile` 沒有編入，
# 每一列都會在 `replay` 失敗。

set -uo pipefail
script_path="${0:A}"
script_dir="${script_path:h}"

if [ "${1:-}" = --help ] || [ "${1:-}" = -h ] || [ $# -eq 0 ]; then
    sed -n '2,25p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi

platform=""
case "$1" in
    --windows) platform=windows; action_dir="$script_dir/actions/win" ;;
    --linux) platform=linux; action_dir="$script_dir/actions/wsl" ;;
    --windows-gtk4) platform=windows-gtk4; action_dir="$script_dir/actions/win" ;;
    *) printf 'first argument must be --windows, --windows-gtk4 or --linux (got %s)\n' "$1" >&2; exit 64 ;;
esac
shift
apps=("$@")
timeout_s="${SWEEP_TIMEOUT:-300}"

output_dir="$script_dir/output"
shots_dir="$output_dir/screenshots"
run_dir="$output_dir/sweep-$platform"
out_csv="$output_dir/$platform-sweep.csv2"
mkdir -p "$run_dir" "$shots_dir"

# The longest prefix that names an app (see sweep_apple.zsh: P15-DARK is an app).
# 能對應到某支 app 的最長前綴(見 sweep_apple.zsh:P15-DARK 是一支 app)。
app_of() {
    local stem="${1%.actions}" candidate="" best=""
    local -a parts=("${(@s:-:)stem}")
    local i
    for i in {1..${#parts}}; do
        candidate="${(j:-:)parts[1,$i]}"
        [ -f "$script_dir/$candidate.swift" ] && best="$candidate"
    done
    printf '%s\n' "$best"
}

files=()
for f in "$action_dir"/P*.actions(N); do
    app="$(app_of "${f:t}")"
    [ -n "$app" ] || continue
    if [ "${#apps[@]}" -gt 0 ] && (( ! ${apps[(Ie)$app]} )); then
        continue
    fi
    # actions/win holds GtkBackend twins as `-gtk4` files; this sweep is WinUI.
    # actions/win 以 `-gtk4` 檔存放 GtkBackend 版本；本 sweep 跑 WinUI。
    if [ "$platform" = windows ] && [[ "${f:t}" == *-gtk4.actions ]]; then
        continue
    fi
    # A `-winui` file drives a control only WinUI draws that way; P46-increment-model-winui failed in the GTK sweep
    # (CI run 51516987923). / `-winui` 檔驅動的是只有 WinUI 才那樣畫的控制項；P46-increment-model-winui 在 GTK sweep 中失敗。
    if [ "$platform" = windows-gtk4 ] && [[ "${f:t}" == *-winui*.actions ]]; then
        continue
    fi
    # --windows-gtk4 takes a file's `-gtk4` twin when there is one, else the file itself
    # (P70-focus-start has no twin; its launch args drive either backend).
    # --windows-gtk4 有 `-gtk4` 對應檔時用它，沒有時用原檔(P70-focus-start 沒有對應檔，它的啟動參數兩個 backend 都適用)。
    if [ "$platform" = windows-gtk4 ] && [[ "${f:t}" != *-gtk4.actions ]] && [ -f "${f%.actions}-gtk4.actions" ]; then
        continue
    fi
    files+=("$f")
done
if [ "${#files[@]}" -eq 0 ]; then
    printf 'no action files matched under %s\n' "$action_dir" >&2
    exit 1
fi
printf '==> %s sweep: %s action files\n' "$platform" "${#files[@]}"

source "$script_dir/test_support/csv2_rows.zsh"
today="$(date +%Y-%m-%d)"
backend=WinUI
[ "$platform" = linux ] && backend=gtk4
test_backend=WinUI
[ "$platform" = windows-gtk4 ] && backend=gtk4 && test_backend=gtk4
device="$(uname -sm)"
csv2_new "$out_csv" \
    "date,platform,backend,app,action_file,result,exit,replay,capture,seconds,screenshot,device,note" \
    "日期,平台,backend,app,動作檔,結果,結束碼,重放,擷取,秒數,擷圖,裝置,備註"

# The `# expect: log-contains <text>` line of a file, or nothing.
# 檔案的 `# expect: log-contains <文字>` 行，沒有則為空。
expectation_of() {
    local line
    line="$(grep -m1 -E '^# *expect: *log-contains .' "$1" 2>/dev/null || true)"
    line="${line#*log-contains }"
    printf '%s' "${line%$'\r'}"
}

# One Linux run: launch, wait for the app's replay line, hold, photograph, close.
# Sets rc, replay_log and shot.
# 一次 Linux 執行：啟動、等 app 的重放行、停留、拍照、關閉。設定 rc、replay_log 與 shot。
run_linux() {
    local f="$1" app="$2" stem="$3" launch_args="$4"
    local exe="$output_dir/$app" events="$run_dir/events-$stem"
    replay_log="$run_dir/$stem-app.log"
    rm -rf "$events"
    mkdir -p "$events"
    if [ ! -x "$exe" ]; then
        printf 'no executable %s\n' "$exe" > "$replay_log"
        rc=127
        return
    fi
    # `${(@Q)${(z)launch_args}}` splits the file's `# launch-args:` into words with shell quoting, so `"Dr Lin"` is one word (P139).
    # `${(@Q)${(z)launch_args}}` 以 shell 引號規則把檔案的 `# launch-args:` 拆成多個詞，`"Dr Lin"` 是一個詞(P139)。
    # A file with see-through lines needs a compositing manager: without one GTK takes a 24-bit
    # visual and a hole can only be opaque. The screen before the launch is what must show
    # through. / 有看穿行的檔案需要合成管理員：沒有的話 GTK 用 24 位元 visual,洞只能是不透明的。啟動前的畫面就是必須透出的東西。
    local behind_before="" compositor=""
    if grep -qE '^# expect: pixel [0-9]+,[0-9]+ behind ' "$f"; then
        if ! pgrep -x xcompmgr >/dev/null 2>&1 && command -v xcompmgr >/dev/null 2>&1; then
            xcompmgr >/dev/null 2>&1 &
            compositor=$!
            sleep 2
        fi
        behind_before="$run_dir/.root-before-$stem.png"
        import -window root "$behind_before" 2>>"$replay_log" || behind_before=""
    fi
    env SCUI_DEBUG_EVENTS_DIR="$events" GDK_BACKEND=x11 GTK_CSD=1 \
        SCUI_GTK_APP_ID="dev.scui.sweep.${stem//[^A-Za-z0-9]/_}" \
        "$exe" --debug "${(@Q)${(z)launch_args}}" -actionfile "$f" > "$replay_log" 2>&1 &
    local pid=$! started=$(date +%s)
    rc=0
    while ! grep -aqE -- '-actionfile: (replayed|failed)' "$replay_log" 2>/dev/null; do
        if ! kill -0 "$pid" 2>/dev/null; then
            wait "$pid"
            rc=$?
            [ "$rc" -eq 0 ] && rc=70
            break
        fi
        if (( $(date +%s) - started > timeout_s )); then
            rc=124
            break
        fi
        sleep 1
    done
    sleep 2
    # The app's own X windows, each photographed, the largest file kept: GTK
    # also maps a 1x1 leader window, which `import` cannot read. Not the root
    # window first: WSLg's X server is rootless and `import -window root`
    # fails there ("missing an image filename"), so the root is the fallback
    # (Xvfb has one).
    # app 自己的 X 視窗逐一拍攝，保留最大的檔案:GTK 另有一個 1x1 的 leader 視窗,`import` 讀不了。不先拍 root:WSLg 的 X
    # 伺服器沒有 root,`import -window root` 在那裡失敗(「missing an image filename」),所以 root 是退路(Xvfb 有)。
    shot="$shots_dir/${app:l}-linux-final-$stem-$(date +%Y%m%d-%H%M%S).png"
    # A window that cannot be read gets its xwininfo written to the log, and a
    # viewable one off the screen is named in the row's note. That is how a
    # WSLg-only failure was found (2026-11-15): one P2 launch in several opened
    # at (-32736, -32736) and stayed there, though the placement helper had
    # moved it to (32, 32) in a work area read as 0,0 1920x1080 (measured with
    # a probe in scui_window_place_in_work_area). -32736 is -32768 + 32, so the
    # window manager had put the window's frame at -32768. xdotool's clicks
    # then miss the window and the replay still reports `replayed`, so no
    # retry: the row fails and says why. Xvfb on CI has no window manager.
    # 讀不了的視窗會把 xwininfo 寫進 log,在螢幕外但可見的視窗會寫進該列的備註。WSLg 專有的失敗就是這樣找到的(2026-11-15):
    # 幾次啟動中有一次 P2 開在 (-32736, -32736) 並停在那裡，而放置輔助函式已把它移到 (32, 32),讀到的工作區是 0,0 1920x1080
    # (以 scui_window_place_in_work_area 中的探針量得)。-32736 是 -32768 + 32,也就是視窗管理員把視窗外框放在 -32768。這時
    # xdotool 的點擊點不到視窗，重放卻照樣回報 `replayed`,所以不重試：該列失敗並說明原因。CI 上的 Xvfb 沒有視窗管理員。
    local id candidate best=0 best_id="" size info
    offscreen=""
    for id in $(xdotool search --pid "$pid" 2>/dev/null); do
        candidate="$run_dir/.window-$id.png"
        # -frame: with a window manager in the session (openbox on CI since
        # 2026-11-17) GTK leaves the title bar to it, drawn on a frame window
        # around the app's own; without -frame the capture had no title bar
        # and P2's #401 check could not be seen. WSLg has no X frame windows.
        # -frame:工作階段裡有視窗管理員時(CI 自 2026-11-17 起有 openbox),GTK 把標題列交給它，畫在 app 視窗外圍的外框視窗上；
        # 不加 -frame 擷圖就沒有標題列,P2 的 #401 檢查看不到。WSLg 沒有 X 外框視窗。
        if ! import -frame -window "$id" "$candidate" 2>>"$replay_log"; then
            info="$(xwininfo -id "$id" 2>&1 | grep -E 'Absolute|Width|Height|Map State' | tr -s ' ' | tr '\n' ';')"
            printf 'unreadable window %s:%s\n' "$id" "$info" >> "$replay_log"
            if [[ "$info" == *IsViewable* && "$info" == *"upper-left X: -"* ]]; then
                offscreen="window off screen:${info%%; Width*}"
            fi
            continue
        fi
        size=$(wc -c < "$candidate")
        if [ "$size" -gt "$best" ]; then
            best=$size
            mv -f "$candidate" "$shot"
            best_id=$id
        else
            rm -f "$candidate"
        fi
    done
    # Keep a desktop capture for diagnostics, never as proof of an app capture.
    # 桌面截圖只供診斷，不算作應用程式截圖。
    if [ "$best" -eq 0 ]; then
        shot=""
        if [ -z "$offscreen" ]; then
            local diagnostic="$run_dir/$stem-desktop.png"
            if import -window root "$diagnostic" 2>>"$replay_log"; then
                printf 'No app window captured; desktop diagnostic: %s\n' "$diagnostic" >> "$replay_log"
            fi
        fi
    fi
    # See-through lines (`X,Y behind TOL NAME`, P132, 2026-12-01): import drops a 32-bit
    # window's alpha (every pixel read 255 under xcompmgr in CI 46607691257), so the
    # proof is what the screen shows. The final capture becomes the screen's pixels over
    # the window's frame, and the behind capture the same rectangle before the launch.
    # 看穿行(`X,Y behind TOL NAME`,P132,2026-12-01):import 會丟掉 32 位元視窗的 alpha(CI 46607691257 在 xcompmgr 下
    # 每個像素都讀到 255),所以證據是螢幕上顯示的東西。最後擷圖改為視窗外框範圍內的螢幕像素，behind 擷圖則是啟動前的同一個矩形。
    if [ -n "$behind_before" ] && [ -n "$best_id" ]; then
        local geo fx fy fw fh after="$run_dir/.root-after-$stem.png"
        geo="$(xwininfo -frame -id "$best_id" 2>/dev/null)"
        fx="$(print -r -- "$geo" | sed -nE 's/^ *Absolute upper-left X: *(-?[0-9]+)$/\1/p')"
        fy="$(print -r -- "$geo" | sed -nE 's/^ *Absolute upper-left Y: *(-?[0-9]+)$/\1/p')"
        fw="$(print -r -- "$geo" | sed -nE 's/^ *Width: *([0-9]+)$/\1/p')"
        fh="$(print -r -- "$geo" | sed -nE 's/^ *Height: *([0-9]+)$/\1/p')"
        printf 'frame of window %s: %sx%s+%s+%s\n' "$best_id" "$fw" "$fh" "$fx" "$fy" >> "$replay_log"
        if [ -n "$fx" ] && [ -n "$fy" ] && [ -n "$fw" ] && [ -n "$fh" ] \
            && import -window root "$after" 2>>"$replay_log" \
            && convert "$after" -crop "${fw}x${fh}+${fx}+${fy}" +repage "png32:$shot" 2>>"$replay_log"; then
            # png32: an all-grey crop is otherwise written as a greyscale PNG, which png_pixel.py does not read (CI 46767247539).
            behind_shot="$run_dir/$stem-behind.png"
            convert "$behind_before" -crop "${fw}x${fh}+${fx}+${fy}" +repage "png32:$behind_shot" 2>>"$replay_log" \
                || behind_shot=""
        else
            printf 'no screen capture over the frame; behind lines are UNMET\n' >> "$replay_log"
        fi
    fi
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    [ -n "$compositor" ] && kill "$compositor" 2>/dev/null
    local -a event_logs=("$events"/*.log(N))
    if (( ${#event_logs} )); then
        cat "${event_logs[@]}" >> "$replay_log"
    fi
}

for f in "${files[@]}"; do
    name="${f:t}"
    app="$(app_of "$name")"
    stem="${name%.actions}"
    log="$run_dir/$stem.log"
    marker="$run_dir/.started-$stem"
    touch "$marker"
    started=$(date +%s)
    launch_args="$(grep -m1 -E '^# *launch-args:' "$f" | sed -E 's/^# *launch-args: *//')"
    shot=""
    replay_log=""
    offscreen=""
    rc=0
    behind_shot=""

    if [ "$platform" != linux ]; then
        # TEST_BACKEND=WinUI: with a -gtk4 build beside the WinUI one, test.zsh
        # refuses to guess (six of eight files failed that way locally,
        # 2026-11-15). -n: the builds are the SCUI_DEBUG=1 ones made beforehand.
        # TEST_BACKEND=WinUI:旁邊有 -gtk4 建置時 test.zsh 拒絕猜測(本機 8 份中有 6 份因此失敗,2026-11-15)。-n:用事先建好的
        # SCUI_DEBUG=1 建置。
        TEST_BACKEND=$test_backend TEST_APP_ARGS="--debug${launch_args:+ $launch_args}" \
            timeout "$timeout_s" zsh "$script_dir/test.zsh" "$app" -win -n --showtime 2 --actionfile "$f" > "$log" 2>&1
        rc=$?
        replay_log="$log"
        [ -f "$output_dir/${app:l}-actionfile.log" ] && cp "$output_dir/${app:l}-actionfile.log" "$run_dir/$stem-actionfile.log" \
            && replay_log="$run_dir/$stem-actionfile.log"
        # The app's own events, whole and with their times: test.zsh prints a filtered, sorted summary, which
        # could not show where P6 stopped waiting for a frame (run 51339351112, 2026-12-23).
        # app 自己的事件，完整且帶時間:test.zsh 印的是篩選並排序過的摘要，看不出 P6 停在哪裡等影格(run 51339351112,2026-12-23)。
        [ -f "$script_dir/debug-events/${app:l}-debug-events.log" ] \
            && cp "$script_dir/debug-events/${app:l}-debug-events.log" "$run_dir/$stem-events.log"
        for s in "$shots_dir"/${app:l}-windows*-final-*.png(N.om); do
            [ "$s" -nt "$marker" ] && shot="$s"
            break
        done
    else
        run_linux "$f" "$app" "$stem" "$launch_args" > "$log" 2>&1
    fi
    elapsed=$(( $(date +%s) - started ))

    replay=fail
    note=""
    if [ -f "$replay_log" ] && grep -aq -- "-actionfile: replayed $name" "$replay_log"; then
        replay=ok
    elif [ -f "$replay_log" ]; then
        note="$(grep -a -m1 -- "-actionfile: failed" "$replay_log" | cut -c1-160)"
    fi
    capture=fail
    [ -n "$shot" ] && [ -s "$shot" ] && capture=ok
    [ -n "$offscreen" ] && note="$offscreen${note:+; $note}"

    # test.zsh checks the expectation itself on Windows (exit 8); on Linux it is checked here.
    # Windows 上 test.zsh 自己檢查(結束碼 8);Linux 在這裡檢查。
    expected="$(expectation_of "$f")"
    if [ "$platform" = linux ] && [ -n "$expected" ] && [ "$rc" -eq 0 ]; then
        if ! grep -aqF -- "$expected" "$replay_log"; then
            rc=8
            note="expect UNMET: $expected${note:+; $note}"
        fi
    fi

    # `# expect: pixel` lines on Linux, against this run's final capture, through
    # test_support/png_pixel.py --expect, as test_common.zsh does on Windows (2026-12-01). No
    # capture is UNMET. Each result goes to the log; a failure fails the row with 8 and is
    # named in its note. / Linux 上的 `# expect: pixel` 行，經 png_pixel.py --expect 對這次的最後擷圖檢查，
    # 與 test_common.zsh 在 Windows 上相同。沒有擷圖算 UNMET;失敗時該列以 8 判失敗，並在 note 中點名。
    if [ "$platform" = linux ]; then
        while IFS= read -r pixel_line; do
            pixel_status=0
            pixel_result="$(python3 -I "$script_dir/test_support/png_pixel.py" --expect \
                "${pixel_line#\# expect: pixel }" "${shot:-}" ${behind_shot:+"$behind_shot"} 2>&1)" || pixel_status=$?
            if [ "$pixel_status" -eq 0 ]; then
                print -r -- "==> expect: MET -- $pixel_result" >> "$log"
            else
                print -r -- "!! expect: UNMET -- $pixel_result" >> "$log"
                rc=8
                note="pixel UNMET: ${pixel_result%% FAIL *}${note:+; $note}"
            fi
        done < <(grep -E '^# expect: pixel ' "$f" || true)
    fi

    result=fail
    [ "$rc" -eq 0 ] && [ "$replay" = ok ] && [ "$capture" = ok ] && result=pass
    # `# expect: process-exits` (P10-ctrl-q): the file passes when the app ended itself during the replay, as
    # ActionFileReplay reports from atexit; a crash or a kill writes no such line. There is no window left to photograph.
    # `# expect: process-exits`(P10-ctrl-q):app 在重放期間自己結束才算通過，依據是 ActionFileReplay 由 atexit 寫出的那一行；
    # 當掉或被結束都不會寫。此時已沒有視窗可拍。
    if grep -qE '^# *expect: *process-exits' "$f"; then
        result=fail note="the app did not end itself"
        if [ "$rc" -eq 8 ]; then  # another expect: line of the file is UNMET / 該檔案另一行 expect: 未達成
            note="an expect: line is UNMET; see the log"
        elif grep -aqE -- '-actionfile: .*the app exited during action' "$replay_log" 2>/dev/null; then
            result=pass note="the app ended itself, as the file expects"
        fi
    fi
    [ "$rc" -eq 124 ] && result=timeout
    csv2_append "$out_csv" "$today" "$platform" "$backend" "$app" "$name" "$result" "$rc" "$replay" "$capture" \
        "$elapsed" "${shot:t}" "$device" "$note"
    printf '    %-6s %-44s %-7s rc=%-3s replay=%-4s capture=%-4s %4ss\n' \
        "$app" "$name" "$result" "$rc" "$replay" "$capture" "$elapsed"
    rm -f "$marker"
done

total=$(csv2 -r --json -i "$out_csv" | grep -c '"record":' || true)
passed=$(csv2 -r --json -i "$out_csv" | grep -c '"result":"pass"' || true)
printf '==> %s: %s of %s action files pass; written to %s\n' "$platform" "$passed" "$total" "$out_csv"
