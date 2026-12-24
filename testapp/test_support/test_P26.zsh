#!/usr/bin/env zsh
# P26 networking: the appCache behaviour, then the usual GUI dry-run.
#
#   zsh testapp/test.zsh P26                 cache checks, then the window
#   zsh testapp/test.zsh P26 --cache-only    just the cache checks
#   zsh testapp/test.zsh P26 --skip-cache    just the window
#
# P26 網路功能：先驗證 appCache 行為，再進行慣例的 GUI dry-run。
#
# Unlike every other test_Pn this one does more than set variables and hand over
# to test_common. A cache is only observable across runs -- fetch, then fetch
# again and see that nothing was downloaded -- and test_common launches an app
# once. The cache half is written here; the window half still goes to
# test_common so P26 reports in the same shape as everything else.
#
# 與其他每一支 test_Pn 不同，本腳本不只是設定變數然後交棒給 test_common。快取的行為唯有跨多次
# 執行才觀察得到——先抓取一次，再抓取一次並確認什麼都沒下載——而 test_common 只會啟動 app 一次。
# 快取的部分寫在此處；視窗的部分仍交給 test_common，使 P26 的回報格式與其他測試一致。
#
# Every check asserts rather than prints. The scratchpad version of this only
# showed the index and left the reading to a person, which is how two runs that
# re-downloaded every time were mistaken for a working cache.
# 每一項檢查都是斷言而非印出。本測試在 scratchpad 中的版本只顯示索引、把判讀留給人，而那正是
# 「連續兩次都重新下載」曾被誤認為「快取正常運作」的原因。

set -uo pipefail

support_dir="${0:a:h}"
script_dir="${support_dir:h}"
script_path="${0:a}"

if [ "${1:-}" = --help ] || [ "${1:-}" = -h ]; then
    sed -n '2,20p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi

run_cache=1
run_window=1
passthrough=()
for argument in "$@"; do
    case "$argument" in
        --cache-only) run_window=0 ;;
        --skip-cache) run_cache=0 ;;
        *) passthrough+=("$argument") ;;
    esac
done

# The cache checks run the Linux or macOS build. A run of the Windows build (`-win`) used to run them through
# `wsl.exe -d Ubuntu` all the same: a CI runner has no such distribution, so five checks failed and the Windows
# window was never opened (runs 51490190840 and 51494855384). They are left out there, and said to be.
# 快取檢查跑的是 Linux 或 macOS 的建置。執行 Windows 建置(`-win`)時，過去仍經由 `wsl.exe -d Ubuntu` 去跑:CI runner 沒有
# 這個發行版，於是五項檢查失敗,Windows 的視窗從未開啟(run 51490190840 與 51494855384)。該情況下略過，並明白說出。
if (( ${passthrough[(Ie)-win]} || ${passthrough[(Ie)--windows]} )) && [ "$run_cache" -eq 1 ] && [ "$run_window" -eq 1 ]; then
    printf '==> P26 appCache: NOT CHECKED on the Windows build; run without -win for the WSL checks\n'
    run_cache=0
fi

failures=0

# An empty expectation is refused outright.
#
# `check "the same artifact" "$first" "$(artifact_name)"` compared two empty
# strings and passed when nothing had been fetched at all -- a test reporting
# success because both sides were equally absent. Measured: a build without
# SCUI_DEBUG produced no artifacts, and this printed PASS.
#
# 空的預期值一律直接拒絕。
#
# `check "the same artifact" "$first" "$(artifact_name)"` 曾在「根本沒有抓取任何東西」時比較兩個
# 空字串而判定通過——一個因為「兩邊同樣不存在」而回報成功的測試。實測：未帶 SCUI_DEBUG 的建置沒有
# 產生任何 artifact，而此處印出了 PASS。
check() {
    local label="$1" expected="$2" actual="$3"
    if [ -z "$expected" ]; then
        printf '    FAIL  %s\n' "$label"
        printf '          nothing to compare against; an earlier step produced no value\n'
        failures=$((failures + 1))
        return
    fi
    if [ "$expected" = "$actual" ]; then
        printf '    PASS  %s\n' "$label"
    else
        printf '    FAIL  %s\n' "$label"
        printf '          expected %s, got %s\n' "$expected" "$actual"
        failures=$((failures + 1))
    fi
}

# Where the steps run, and where the cache lives, depend on the host.
#
# This used to be WSL and only WSL: a `wsl()` helper wrapping `wsl.exe`, paths
# under $HOME/proj/swift-cross-ui, and the wsl action file. On a Mac that failed
# at the first step with `command not found: wsl.exe`, the cache checks all
# failed, and the GUI run was skipped -- so P26 read as a launch failure in the
# coverage matrix when the app itself runs here perfectly well.
#
# One invocation per step either way, rather than a single long script, so a step
# that hangs is identifiable from the output rather than taking the rest with it.
#
# 步驟在何處執行、快取位於何處，取決於主機。
#
# 此處原本只支援 WSL：一個包裝 `wsl.exe` 的 `wsl()` 輔助函式、位於 $HOME/proj/swift-cross-ui 之下的
# 路徑，以及 wsl 的動作檔。在 Mac 上，它在第一步就以 `command not found: wsl.exe` 失敗，快取檢查
# 全數失敗，GUI 執行亦被跳過——於是 P26 在覆蓋率矩陣中讀起來像是啟動失敗，而該 app 在此處其實
# 執行得很好。
#
# 無論哪一種，都是每個步驟各自呼叫一次而非合併為一個長腳本，如此某個卡住的步驟可從輸出中辨識出來，
# 而不會把其餘步驟一併拖住。
case "$(uname -s 2>/dev/null || printf unknown)" in
    Darwin) host_kind=mac ;;
    MINGW*|MSYS*|CYGWIN*) host_kind=windows ;;
    *) host_kind=other ;;
esac

exe=P26
display_env="export GDK_BACKEND=x11 GTK_CSD=1;"
if [ "$host_kind" = mac ]; then
    # Local, and the cache is where macOS puts caches. The app reports the path
    # itself -- "cache dir /Users/<user>/Library/Caches/P26/appCache" -- which is
    # where this value came from rather than a guess at the convention.
    # 在本機執行，快取位於 macOS 放置快取之處。該路徑是 app 自己回報的
    # ——「cache dir /Users/<user>/Library/Caches/P26/appCache」——此值取自該回報，而非對慣例的猜測。
    wsl() { zsh -lc "$1"; }
    # TEST_BACKEND=gtk4 tests P26-gtk4, built with -gtk4; its cache folder has the same name as the executable. Until
    # 2026-12-24 these checks built and ran the AppKit P26 all the same: that build took 687 s on a CI runner that had
    # built only for GTK, and the 600 s limit ended the run before one check (run 51494855384). GTK on macOS has no x11
    # display, so display_env is empty here.
    # TEST_BACKEND=gtk4 時測的是以 -gtk4 建置的 P26-gtk4,快取資料夾與執行檔同名。2026-12-24 之前,這些檢查照樣建置並執行 AppKit 版的
    # P26:在只建置過 GTK 的 CI runner 上花了 687 秒,600 秒的上限在第一項檢查之前就結束了整次執行(run 51494855384)。macOS 上的
    # GTK 沒有 x11 display,因此這裡的 display_env 是空的。
    display_env=""
    build_flag=""
    file_tag=""
    if [ "${TEST_BACKEND:-}" = gtk4 ]; then
        exe=P26-gtk4
        build_flag=" -gtk4"
        file_tag="-gtk4"
    fi
    cache_dir="$HOME/Library/Caches/$exe/appCache"
    app_dir="$script_dir/output"
    actions="$script_dir/actions/mac/P26-swiftcrossui-tab$file_tag.actions"
    repo_root="${script_dir:h}"
    render_env=""
    build_step="cd $repo_root && SCUI_DEBUG=1 zsh testapp/compile.zsh$build_flag P26 2>&1 | grep -E 'error:|complete!'"
    gui_target=macos
else
    # Already inside WSL (capture_gtk.zsh --wsl runs there): run the step here.
    # Going back out through wsl.exe from inside WSL failed the appCache checks
    # twice on 2026-10-22 ("index has two headers and one record: expected 3,
    # got 0") while the same script from Windows passed.
    # 已經在 WSL 裡面(capture_gtk.zsh --wsl 就在那裡跑):就在這裡執行。2026-10-22 從 WSL 內部再經 wsl.exe 繞出去，appCache
    # 檢查兩次都失敗(「index has two headers and one record:expected 3, got 0」),同一支腳本從 Windows 執行則通過。
    if [ "$host_kind" = other ]; then
        wsl() { zsh -lc "$1"; }
    else
        wsl() {
            MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- zsh -lc "$1"
        }
    fi
    cache_dir='$HOME/.cache/P26/appCache'
    app_dir='$HOME/proj/swift-cross-ui/testapp/output'
    actions='$HOME/proj/swift-cross-ui/testapp/actions/wsl/P26-swiftcrossui-tab.actions'
    render_env="${TEST_RENDER_ENV:-GALLIUM_DRIVER=d3d12 MESA_D3D12_DEFAULT_ADAPTER_NAME=NVIDIA GSK_DEBUG=renderer}"
    build_step="cd \$HOME/proj/swift-cross-ui && SCUI_DEBUG=1 zsh testapp/compile.zsh P26 2>&1 | grep -E 'error:|complete!'"
    gui_target=wsl
fi

# The action file switches to the SwiftCrossUI tab, and without it nothing is
# fetched at all: TabView builds only the selected tab and AsyncImage is on the
# third one. Found the hard way -- four runs reported an empty cache, and the
# cache had never been asked for anything.
# 該動作檔會切換至 SwiftCrossUI 分頁；少了它便完全不會發生任何抓取，因為 TabView 只建構被選取的
# 分頁，而 AsyncImage 位於第三個分頁上。此事是吃過虧才知道的——四次執行都回報快取為空，而事實是
# 從頭到尾沒有人向快取要過東西。
launch() {
    wsl "$display_env cd $app_dir && pkill -x $exe 2>/dev/null; sleep 1; \
        (env $render_env ./$exe --debug $1 -actionfile $actions > /tmp/p26-test.log 2>&1 &); \
        sleep 14; pkill -x $exe 2>/dev/null; sleep 1" > /dev/null 2>&1
}

artifact_count() {
    wsl "ls $cache_dir/artifacts 2>/dev/null | wc -l" | tr -d ' \r\n'
}

artifact_name() {
    wsl "ls $cache_dir/artifacts 2>/dev/null | head -1" | tr -d ' \r\n'
}

index_lines() {
    wsl "wc -l < $cache_dir/appCache.csv2 2>/dev/null || printf 0" | tr -d ' \r\n'
}

if [ "$run_cache" -eq 1 ]; then
    printf '==> P26 appCache\n'

    # SCUI_DEBUG=1 is not optional here. Without it -actionfile is not compiled
    # into the binary, the tab is never switched, AsyncImage never runs, and
    # every check below examines a cache nobody asked for anything. That is not
    # hypothetical: it happened, and the run reported PASS on two of the checks
    # because both sides of the comparison were equally empty.
    # 此處的 SCUI_DEBUG=1 並非可選。少了它，-actionfile 不會被編入執行檔，分頁不會切換，AsyncImage
    # 不會執行，而下方每一項檢查所檢視的，都是一個沒有人向它要過任何東西的快取。這並非假設：它確實
    # 發生過，且該次執行有兩項檢查回報 PASS——因為比較的兩邊同樣是空的。
    printf '  building P26 with SCUI_DEBUG=1\n'
    wsl "$build_step" | sed 's/^/    /'

    # One launch with no action file before step 1, so the first counted launch
    # is not also the first start of a freshly built GTK app. Measured 2026-11-07
    # in WSL, right after a full rebuild on Swift 6.4.2: step 1 read 0 artifacts and
    # 0 index lines (the 14 s launch never reached the fetching tab), while the
    # cache itself worked -- the next steps found the artifact, and an immediate
    # rerun passed all seven checks. This is the "WSL appCache failure" of
    # 2026-11-06. Without -actionfile the tab is not switched, so nothing is
    # fetched, and step 1 empties the cache anyway.
    # 第 1 步之前先啟動一次、不帶動作檔，讓第一次被計數的啟動不必同時是剛建好的 GTK app 的第一次啟動。
    # 2026-11-07 在 WSL 實測(Swift 6.4.2 全部重建之後):第 1 步讀到 0 個 artifact、索引 0 行(14 秒的啟動
    # 沒走到會抓取的分頁),而快取本身正常——後面的步驟都找得到 artifact,緊接著重跑則七項全過。這就是
    # 2026-11-06 記下的「WSL appCache 失敗」。不帶 -actionfile 就不會切換分頁，也就不會抓取，而第 1 步本來就會清空快取。
    printf '  warming up P26 (one launch, no action file)\n'
    wsl "$display_env cd $app_dir && pkill -x $exe 2>/dev/null; sleep 1; \
        (env $render_env ./$exe > /tmp/p26-warmup.log 2>&1 &); \
        sleep 14; pkill -x $exe 2>/dev/null; sleep 1" > /dev/null 2>&1

    printf '\n  1. an empty cache fills itself on the first fetch\n'
    wsl "rm -rf \$HOME/.cache/P26" > /dev/null 2>&1
    launch ""
    check "one artifact written" 1 "$(artifact_count)"
    # Three lines: two csv2 headers and one record. A .csv2 carries two headers,
    # and a file with one would have the first record read as the missing second
    # header and silently dropped.
    # 三行：兩列 csv2 標頭加一筆記錄。`.csv2` 帶有兩列標頭；若只有一列，第一筆記錄會被當成缺少的
    # 第二列標頭而靜默消失。
    check "index has two headers and one record" 3 "$(index_lines)"
    first="$(artifact_name)"

    printf '\n  2. a second run reuses it rather than downloading again\n'
    launch ""
    check "still one artifact" 1 "$(artifact_count)"
    check "the same artifact" "$first" "$(artifact_name)"

    printf '\n  3. -force fetches the body and replaces it\n'
    launch "-force"
    check "still one artifact" 1 "$(artifact_count)"
    if [ "$(artifact_name)" = "$first" ]; then
        printf '    FAIL  the artifact was not replaced\n'
        printf '          -force served the cached copy instead of fetching\n'
        failures=$((failures + 1))
    else
        printf '    PASS  the artifact was replaced\n'
    fi
    forced="$(artifact_name)"

    printf '\n  4. the policy is not stuck -- a plain run reuses again\n'
    launch ""
    check "the forced artifact is reused" "$forced" "$(artifact_name)"

    printf '\n  index:\n'
    wsl "cat $cache_dir/appCache.csv2 2>/dev/null" | sed 's/^/    /' | cut -c1-150

    printf '\n==> %s\n' \
        "$([ "$failures" -eq 0 ] && printf 'appCache: all checks pass' \
            || printf "appCache: $failures FAILED")"
fi

if [ "$run_window" -eq 0 ]; then
    exit "$([ "$failures" -eq 0 ] && printf 0 || printf 1)"
fi

if [ "$failures" -ne 0 ]; then
    printf '\n==> the last cache launch (/tmp/p26-test.log):\n'
    wsl "tail -40 /tmp/p26-test.log 2>/dev/null" | cut -c1-240 | sed 's/^/    /'
    printf '\n==> skipping the GUI run; the cache checks failed\n'
    exit 1
fi

printf '\n'
export TEST_APP="P26"
# "P26: networking", colon included, because that is P26.swift's WindowGroup
# title and the capture matches it as a substring. Until 2026-09-27 this read
# "P26 networking", which is a substring of nothing on screen, so every macOS
# capture of P26 fell back to the whole desktop and still counted as a capture.
# Found by the first macOS sweep, which checks capture sizes.
# 「P26: networking」,連冒號一起,因為那是 P26.swift 的 WindowGroup 標題,而擷圖以子字串比對它。
# 2026-09-27 之前這裡寫的是「P26 networking」,它不是畫面上任何東西的子字串,因此 P26 在 macOS 上的
# 每一張擷圖都退回成整個桌面,卻仍然被算成一張擷圖。由第一次 macOS sweep 發現——它會檢查擷圖尺寸。
export TEST_TITLE="P26: networking"
export TEST_LOG_NAME="p26-debug-events.log"
export TEST_MARKER="RENDER COMPLETE"
export TEST_SUMMARY_PATTERN="RENDER COMPLETE|cache dir|index rows"
export TEST_TARGET="$gui_target"
exec zsh "$support_dir/test_common.zsh" "${passthrough[@]}"
