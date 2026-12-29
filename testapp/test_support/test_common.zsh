#!/usr/bin/env zsh
# Shared GUI dry-run helper for test_P*.zsh wrappers.
#
# The flow intentionally matches test_P8.zsh: build, launch, take an early
# screenshot, optionally wait for an app render marker, keep the window open for
# tester collaboration, take a final screenshot, close, and print diagnostics.

set -euo pipefail

support_dir="${0:a:h}"
script_dir="${support_dir:h}"
script_path="${0:a}"
app="${TEST_APP:?TEST_APP is required}"
title="${TEST_TITLE:-$app}"
# The final screenshot is of the app's window by title, unless
# TEST_FINAL_CAPTURE=desktop. That is for a result that lives in another window:
# P81's pass condition is a sheet over its second window, and a capture of
# window A by title could never show it (2026-10-22). The 1 s and timeout
# captures stay on the window either way.
# 最後那張截圖依標題拍 app 的視窗，除非設了 TEST_FINAL_CAPTURE=desktop。那是給「結果在另一個視窗裡」的情況用的:P81 的
# 通過條件是第二個視窗上的 sheet,依標題拍視窗 A 永遠拍不到它(2026-10-22)。1 秒與逾時的截圖不論如何都拍視窗。
final_window=(-w "$title")
[ "${TEST_FINAL_CAPTURE:-}" = desktop ] && final_window=()
log_name="${TEST_LOG_NAME:-${app:l}-debug-events.log}"
marker="${TEST_MARKER:-}"
timeout_seconds="${TEST_TIMEOUT_SECONDS:-30}"
showtime_seconds="${TEST_SHOWTIME_SECONDS:-30}"
target="${TEST_TARGET:-wsl}"
target_explicit=0
device_name=""

# WHERE THE APPS' OWN DEBUG-EVENT LOGS GO, and the single contract that decides
# it: the environment variable `SCUI_DEBUG_EVENTS_DIR`.
#
# Every app reads it and falls back to its current working directory when it is
# unset, so a bare `./P44.exe` still writes beside itself and nothing outside a
# launcher changes. This script exports it and creates the directory before each
# launch -- a Foundation write into a directory that does not exist fails through
# `try?` and says nothing at all, which would read as an app that never logged.
#
# Why it exists: 38 of the testapp sources each carried their own copy of
# `URL(fileURLWithPath: FileManager.default.currentDirectoryPath)`, so the log
# landed wherever the app happened to be started from. 83 files had collected
# across the repo root, testapp/ and testapp/output/, 44 of them same-named
# copies from different directories. Re-derive the two numbers with
# `grep -l SCUI_DEBUG_EVENTS_DIR testapp/P*.swift | wc -l` (38 on 2026-09-08) and
# `ls testapp/debug-events | wc -l` (83 on 2026-09-08).
#
# The WSL value names the LINUX copy of the repo, not this one: the app is
# launched from the rsync'd tree under /home/lowei, and /mnt/c would be a
# different checkout. It is expanded here, on the Windows side, so what crosses
# `wsl.exe` is a literal path with no `$` left in it -- see ~/.claude/CLAUDE.md
# on `$var` being eaten crossing Windows to WSL even inside single quotes.
#
# app 自身的 debug-event log 該落在哪裡，以及決定此事的唯一約定：環境變數
# `SCUI_DEBUG_EVENTS_DIR`。
#
# 每支 app 都會讀它，未設定時退回自己的工作目錄，因此直接執行 `./P44.exe` 仍寫在原地，啟動器以外
# 的一切都不改變。本腳本負責 export 它，並在每次啟動前建立該目錄——Foundation 寫入不存在的目錄時
# 會被 `try?` 吞掉，不發出任何聲響，讀起來就像這支 app 從未寫過 log。
#
# 它的由來：38 支 testapp 原始碼各自帶著一份
# `URL(fileURLWithPath: FileManager.default.currentDirectoryPath)`，於是 log 落在 app 當時的啟動
# 目錄，最終在 repo 根目錄、testapp/ 與 testapp/output/ 之間累積了 83 個檔案，其中 44 個是來自不同
# 目錄的同名副本。這兩個數字的重新推導指令見上方英文段落。
#
# WSL 所用的值指向 repo 的 **Linux 副本**，而非此處這一份：app 是由 /home/lowei 底下經 rsync 的樹
# 啟動的，而 /mnt/c 會是另一份 checkout。該值在 Windows 這一側就展開，因此穿過 `wsl.exe` 的是一條
# 不含 `$` 的字面路徑——`$var` 跨越 Windows 到 WSL 時即使加了單引號也會被吃掉，詳見
# ~/.claude/CLAUDE.md。
events_dir="$script_dir/debug-events"
wsl_events_dir="/home/lowei/proj/swift-cross-ui/testapp/debug-events"

# Where the macOS run assembles its .app, and what it assembles from.
#
# The bundle is kept out of Git and only the small template is tracked; each run
# replaces one executable inside it. See run_macos for why it is built at all.
# macOS 執行時所組出的 .app 位置，以及其來源。該 bundle 不納入 Git，僅追蹤小型 template；
# 每次執行只替換其中的一個執行檔。為何要組 bundle，見 run_macos。
mac_bundle_root="$script_dir/.macApp"
mac_template_dir="$script_dir/macContainer/appTemplate.app"
mac_bundle_dir="$mac_bundle_root/debugTarget.app"
mac_bundle_executable="$mac_bundle_dir/Contents/MacOS/debugTarget"
mac_app_pid=""
do_build=1
summary_pattern="${TEST_SUMMARY_PATTERN:-RENDER COMPLETE|content:|geometry|size|scroll|Scroll|#}"
app_args="${TEST_APP_ARGS:---debug}"
# SCUI_UPDATE_STATS=1: the app reports its update timings (UpdateTimings.swift).
# SCUI_UPDATE_STATS=1:app 回報它的更新耗時(UpdateTimings.swift)。
if [ "${SCUI_UPDATE_STATS:-0}" = 1 ]; then
    app_args="$app_args --update-stats"
fi
host_uname="$(uname -s 2>/dev/null || printf unknown)"

windows_path_mixed() {
    if command -v cygpath >/dev/null 2>&1; then
        cygpath -m "$1"
        return
    fi

    case "$1" in
        /?/*)
            local drive rest
            drive="$(printf '%s' "$1" | cut -c 2 | tr '[:lower:]' '[:upper:]')"
            rest="$(printf '%s' "$1" | cut -c 4-)"
            printf '%s:/%s\n' "$drive" "$rest"
            ;;
        /cygdrive/?/*)
            local drive rest
            drive="$(printf '%s' "$1" | cut -c 11 | tr '[:lower:]' '[:upper:]')"
            rest="$(printf '%s' "$1" | cut -c 13-)"
            printf '%s:/%s\n' "$drive" "$rest"
            ;;
        *)
            printf '%s\n' "$1"
            ;;
    esac
}

posix_path() {
    if command -v cygpath >/dev/null 2>&1; then
        cygpath -u "$1"
        return
    fi

    case "$1" in
        [A-Za-z]:/*)
            local drive rest
            drive="$(printf '%s' "$1" | cut -c 1 | tr '[:upper:]' '[:lower:]')"
            rest="$(printf '%s' "$1" | cut -c 4-)"
            printf '/%s/%s\n' "$drive" "$rest"
            ;;
        [A-Za-z]:\\*)
            local drive rest
            drive="$(printf '%s' "$1" | cut -c 1 | tr '[:upper:]' '[:lower:]')"
            rest="$(printf '%s' "$1" | cut -c 4- | tr '\\' '/')"
            printf '/%s/%s\n' "$drive" "$rest"
            ;;
        *)
            printf '%s\n' "$1"
            ;;
    esac
}

# Environment the app is launched with, as `NAME=value` pairs separated by
# spaces. Empty for most apps.
#
# Some diagnostics live in SwiftCrossUI itself rather than in the test app, and
# those are gated on an environment variable because the library has no
# command line to read. P7 needs SCUI_DEBUG_SPLIT: without it the run still
# reports every content size, but not the bounds the layout system hands the
# backend nor where the divider actually ended up -- and content width is not
# pane width. Reading one as the other produced two confident, wrong diagnoses
# of #556 before the variable existed.
# app 啟動時附帶的環境變數，格式為以空白分隔的 `NAME=value`，多數 app 為空。
#
# 部分診斷位於 SwiftCrossUI 本身而非測試 app，只能以環境變數開關，因為函式庫讀不到
# 命令列。P7 需要 SCUI_DEBUG_SPLIT：少了它仍會回報所有內容尺寸，但看不到 layout
# 系統交給 backend 的上下界，也看不到分隔線最後停在哪——而內容寬度並不等於 pane
# 寬度，把兩者混為一談曾對 #556 造成兩次自信但錯誤的判斷。
#
# GtkBackend runs dark by default, on Windows, under WSL and on the Mac alike, so
# the three captures of one app differ in layout rather than in theme: on
# 2026-10-22 WSL drew P0 and P44 light while the other two were dark. Set
# SCUI_GTK_COLOR_SCHEME=light, or =system to follow the host, to change it. Only
# GtkBackend reads the variable; WinUI, AppKit, UIKit and Android ignore it.
# GtkBackend 預設以深色執行，Windows、WSL 與 Mac 皆然，使同一支 app 的三張擷圖只差在版面而非主題:
# 2026-10-22 WSL 把 P0 與 P44 畫成淺色，另外兩邊是深色。要改就設 SCUI_GTK_COLOR_SCHEME=light,或 =system
# 跟隨主機。只有 GtkBackend 讀這個變數;WinUI、AppKit、UIKit 與 Android 都不理會。
app_env="SCUI_GTK_COLOR_SCHEME=${SCUI_GTK_COLOR_SCHEME:-dark}${TEST_APP_ENV:+ $TEST_APP_ENV}"

# An optional second log to clear before the run and include in the summary.
# Diagnostics that live in the library write their own file rather than the
# app's, so without this the run would silently report only half of what it
# collected -- and a summary that looks complete while missing the deciding
# numbers is worse than one that is obviously empty.
# 可選的第二個 log：執行前一併清空，摘要時一併納入。位於函式庫的診斷會寫自己的檔案
# 而非 app 的，若不處理，執行結果會靜默地只呈現一半——而看起來完整卻缺少關鍵數字的
# 摘要，比明顯空白的摘要更危險。
extra_log="${TEST_EXTRA_LOG:-}"

# The remote command is assembled here rather than tested inside the string
# sent to WSL. A conditional written there is parsed before it is evaluated, so
# an empty name still leaves `: >` with nothing to redirect into and the whole
# command dies with `parse error near ';'` -- before the app is ever launched.
# Building the fragment in advance means the empty case contributes no text.
# 遠端指令在此組好，而不是在送往 WSL 的字串內做條件判斷。字串裡的條件式會先被解析
# 再求值，因此名稱為空時 `: >` 仍然沒有重導向目標，整條指令會以
# `parse error near ';'` 失敗——而且是在 app 啟動之前。事先組好片段，空值就不會
# 產生任何文字。
clear_extra_fragment=""
if [ -n "$extra_log" ]; then
    clear_extra_fragment=" && : > $extra_log"
fi

# A CSV action file to replay once the window is up, for `--actionfile`.
#
# Handled by the backend rather than by the app, so it works for every Pn
# without any of them knowing about it -- see Sources/GtkBackend/
# ActionFileReplay.swift and the format in Sources/InputEvent/README.md.
#
# `--actionfile` with no path uses testapp/actions/<app>-*.actions, because the
# common case is one file per app named after it and typing the path each time
# invites the wrong one being replayed against the right app.
#
# 供 `--actionfile` 使用：待視窗出現後重放的 CSV 動作檔。
#
# 由 backend 而非 app 處理，因此每一支 Pn 都不需要知道它的存在——詳見
# Sources/GtkBackend/ActionFileReplay.swift，格式見 Sources/InputEvent/README.md。
#
# `--actionfile` 未帶路徑時使用 testapp/actions/<app>-*.actions：常見情況是每支 app 一個以其命名的
# 檔案，而每次都手打路徑，只會招來「對正確的 app 重放了錯誤的檔案」。
action_file="${TEST_ACTION_FILE:-}"
action_file_default=0  # a bare --actionfile, looked up once the target is final / 不帶路徑的 --actionfile,target 確定後才查找
actionfile_log="${app:l}-actionfile.log"
renderer_log="${app:l}-renderer.log"

# Resolved by test.zsh. Defaults are repeated here so the single-test wrappers
# remain usable directly during development.
# 由 test.zsh 解析；此處保留相同預設，讓開發時仍可直接執行單一測試 wrapper。
render_mode="${TEST_RENDER_MODE:-hw}"
render_env="${TEST_RENDER_ENV:-GALLIUM_DRIVER=d3d12 MESA_D3D12_DEFAULT_ADAPTER_NAME=NVIDIA GSK_DEBUG=renderer}"
render_explicit="${TEST_RENDER_EXPLICIT:-0}"

# The platform folder, not the whole tree.
#
# Action files are filed by the platform they passed on, because a list of
# coordinates does not travel: fonts, decorations and display scale all move
# things. Looking in every folder would find a file that works somewhere else
# and run it here, which fails as a series of clicks landing on nothing.
#
# 只在該平台的資料夾中尋找，而非整棵樹。
#
# 動作檔依「通過驗證的平台」歸檔，因為一串座標無法跨平台：字型、視窗裝飾與顯示縮放都會使位置改變。
# 若在所有資料夾中尋找，會找到一個「在別處可用」的檔案並在此執行，其失敗形式是一連串點擊全部落空。
platform_folder() {
    case "$target" in
        windows) printf 'win' ;;
        macos) printf 'mac' ;;
        # Named rather than left to the default. Falling through to `wsl` is how
        # `--ios --actionfile` came to resolve a WSL file and replay it on the
        # Simulator -- the failure the comment above describes, produced by the
        # very function meant to prevent it.
        # 明確列出，而非交給預設值。正是因為落入 `wsl`，`--ios --actionfile` 才會取得一個 WSL
        # 的動作檔並在模擬器上重放——上方註解所描述的那種失敗，由本應防止它的函式親手造成。
        ios) printf 'ios' ;;
        android) printf 'android' ;;
        *) printf 'wsl' ;;
    esac
}

default_action_file() {
    local folder
    folder="$(platform_folder)"
    local candidates=("$script_dir/actions/$folder/$app"-*.actions(N))

    # Drop candidates that belong to a longer-named app.
    #
    # `$app-*.actions` is a prefix glob, and some apps are prefixes of others:
    # P15 and P15-DARK, P6 and P6-v2, P17 and P17-DOE. Asking for P15 matched
    # P15-DARK's file too and the run stopped with "Several action files for
    # P15" -- which reads as two files for one app rather than one file each
    # for two apps.
    #
    # The other names are read from the .swift files rather than listed here,
    # so a new P15-SOMETHING needs no change to this function.
    #
    # 排除屬於「名稱更長的另一支 app」的候選檔。
    #
    # `$app-*.actions` 是前綴 glob，而有些 app 的名稱正是另一些的前綴：P15 與 P15-DARK、P6 與 P6-v2、
    # P17 與 P17-DOE。要求 P15 時會連 P15-DARK 的檔案一起匹配，執行便以「Several action files for
    # P15」中止——那讀起來像是「一支 app 有兩個檔案」，而實際上是「兩支 app 各有一個檔案」。
    #
    # 其他 app 的名稱是自 .swift 檔讀取，而非列在此處，因此日後新增 P15-SOMETHING 不需要更動本函式。
    if [ "${#candidates}" -gt 1 ]; then
        local other kept=()
        local others=("$script_dir"/"$app"-*.swift(N:t:r))
        for candidate in $candidates; do
            local name="${candidate:t}"
            local claimed=0
            for other in $others; do
                if [[ "$name" == "$other"-* ]]; then
                    claimed=1
                    break
                fi
            done
            [ "$claimed" -eq 0 ] && kept+=("$candidate")
        done
        [ "${#kept}" -gt 0 ] && candidates=($kept)
    fi
    # A `-gtk4` file is the GtkBackend twin of the file without the suffix (sweep_apple.zsh,
    # sweep_desktop.zsh): TEST_BACKEND=gtk4 takes the twins, any other backend leaves them,
    # so P91 on a Mac resolves to P91-focusable rather than "Several action files".
    # `-gtk4` 檔是去掉該字尾那份檔案的 GtkBackend 版本：TEST_BACKEND=gtk4 取這些檔，其他 backend 不取，
    # 所以 Mac 上的 P91 解析為 P91-focusable,而不是「Several action files」。
    if [ "${#candidates}" -gt 1 ]; then
        local twins=(${(M)candidates:#*-gtk4.actions}) plain=(${candidates:#*-gtk4.actions})
        if [ "${TEST_BACKEND:-}" = "gtk4" ]; then
            [ "${#twins}" -gt 0 ] && candidates=($twins)
        else
            [ "${#plain}" -gt 0 ] && candidates=($plain)
        fi
    fi
    if [ "${#candidates}" -eq 0 ]; then
        printf 'No action file for %s in %s/actions/%s\n' "$app" "$script_dir" "$folder" >&2
        printf 'A file appears there once it has been verified on that platform.\n' >&2
        exit 66
    fi
    if [ "${#candidates}" -gt 1 ]; then
        printf 'Several action files for %s; name one:\n' "$app" >&2
        printf '  %s\n' "${candidates[@]:t}" >&2
        exit 64
    fi
    printf '%s' "${candidates[1]}"
}

usage() {
    cat <<EOF_USAGE
Usage: ${script_path:t} [--wsl|-win|--windows|--macos|--ios|--android|--both] [-render hw|sw] [-n|--no-build] [--showtime [seconds]|--showtime=seconds|--no-showtime] [--actionfile [path]]

Runs $app with the common UI dry-run flow.

The platform flag is optional. $app declares "$target"; on a host that cannot
drive it, the run moves to one that can and says so. Naming a platform this host
cannot drive is refused rather than redirected.
Default showtime: ${showtime_seconds}s

--actionfile replays a CSV of synthesised clicks and keystrokes once the window
is up. With no path, testapp/actions/$app-*.actions is used. The format is
documented in Sources/InputEvent/README.md.

-render hw|sw selects D3D12/NVIDIA or llvmpipe for WSLg GtkBackend runs.
The default is hw.

The app's own event log goes to testapp/debug-events/$log_name, on every
platform, because this script exports SCUI_DEBUG_EVENTS_DIR. Run the executable
by hand and it writes to the current directory instead, as it always has.
EOF_USAGE
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        -w|--wsl) target="wsl"; target_explicit=1; shift ;;
        -win|--windows) target="windows"; target_explicit=1; shift ;;
        -mac|--macos) target="macos"; target_explicit=1; shift ;;
        # iOS and Android arrived as their own top-level scripts, so reaching
        # them meant knowing a different command and a different flag spelling
        # for the same act -- run this app on that platform. They are targets
        # here like the rest; the scripts stay where they are and do the work.
        # iOS 與 Android 原本各自是頂層腳本，因此要用到它們就得記住另一個命令與另一套旗標寫法，
        # 而所做的其實是同一件事——在某個平台上執行這支 app。此處將它們與其他平台一視同仁地列為
        # target；那兩支腳本仍留在原處並負責實際工作。
        -ios|--ios) target="ios"; target_explicit=1; shift ;;
        -android|--android) target="android"; target_explicit=1; shift ;;
        -b|--both) target="both"; target_explicit=1; shift ;;
        -render|--render)
            [ "$#" -gt 1 ] || { printf -- '%s requires hw or sw\n' "$1" >&2; exit 64; }
            render_mode="$2"
            render_explicit=1
            case "$render_mode" in
                hw) render_env='GALLIUM_DRIVER=d3d12 MESA_D3D12_DEFAULT_ADAPTER_NAME=NVIDIA GSK_DEBUG=renderer' ;;
                sw) render_env='LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe GSK_DEBUG=renderer' ;;
                *) printf 'Invalid -render value: %s (expected hw or sw)\n' "$render_mode" >&2; exit 64 ;;
            esac
            shift 2
            ;;
        -render=*|--render=*)
            render_mode="${1#*=}"
            render_explicit=1
            case "$render_mode" in
                hw) render_env='GALLIUM_DRIVER=d3d12 MESA_D3D12_DEFAULT_ADAPTER_NAME=NVIDIA GSK_DEBUG=renderer' ;;
                sw) render_env='LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe GSK_DEBUG=renderer' ;;
                *) printf 'Invalid -render value: %s (expected hw or sw)\n' "$render_mode" >&2; exit 64 ;;
            esac
            shift
            ;;
        -n|--no-build) do_build=0; shift ;;
        # Only iOS and Android have a device to choose. It lives here rather
        # than only in those two scripts so that one vocabulary covers every
        # platform; the resolution below refuses it where it means nothing.
        # 只有 iOS 與 Android 有裝置可選。此旗標置於此處而非僅存在於那兩支腳本中，是為了讓同一套
        # 詞彙涵蓋所有平台；下方的解析步驟會在它沒有意義之處拒絕它。
        --device)
            [ "$#" -gt 1 ] || { printf -- '--device requires a name or id\n' >&2; exit 64; }
            device_name="$2"
            shift 2
            ;;
        --showtime)
            if [ "$#" -gt 1 ] && [[ "$2" == <-> ]]; then
                showtime_seconds="$2"
                shift 2
            else
                showtime_seconds=30
                shift
            fi
            ;;
        --showtime=*)
            showtime_seconds="${1#*=}"
            if ! [[ "$showtime_seconds" == <-> ]]; then
                printf 'Invalid --showtime value: %s\n' "$showtime_seconds" >&2
                exit 64
            fi
            shift
            ;;
        --no-showtime) showtime_seconds=0; shift ;;
        --actionfile)
            if [ "$#" -gt 1 ] && [ "${2#-}" = "$2" ]; then
                action_file="$2"
                shift 2
            else
                action_file_default=1
                shift
            fi
            ;;
        --actionfile=*) action_file="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 64 ;;
    esac
done

if [ -n "$action_file" ]; then
    action_file="${action_file:A}"
    # Refused here, before the build, rather than discovered after a 30 s window
    # that nothing touched. A bare name is resolved against the current
    # directory, not actions/<platform>/, which is how this was found.
    # 在建置之前就拒絕，而不是等一個 30 秒、沒有人碰過的視窗之後才發現。只給檔名時是相對於目前目錄解析，
    # 而不是 actions/<platform>/——這正是發現它的經過。
    if [ ! -f "$action_file" ]; then
        printf 'Action file not found: %s\n' "$action_file" >&2
        printf 'A bare name is read from the current directory; pass testapp/actions/<platform>/<file>.\n' >&2
        exit 66
    fi
fi

# ==============================================================================
# Which platform this run is for, when nobody said.
#
# Every test script declares a TEST_TARGET, and 23 of the 24 name a Windows or
# WSL one -- they were written on the machine that could run them. On a Mac that
# makes the bare command wrong by default: `zsh testapp/test.zsh P8` resolves to
# `both`, reaches for `wsl.exe`, and fails for a reason that has nothing to do
# with P8.
#
# So a target the host cannot drive is replaced by one it can. The declared
# target is still honoured wherever it works, which matters on Windows: P8 says
# `both` there and `both` is exactly right, so nothing changes for that machine.
#
# An explicitly requested target is never substituted. Asking for `--wsl` on a
# Mac is refused rather than quietly redirected -- a flag that silently runs
# somewhere else is worse than one that fails.
#
# 沒有人指定時，這次執行屬於哪個平台。
#
# 每一支測試腳本都宣告了 TEST_TARGET，而 24 支中有 23 支指定的是 Windows 或 WSL——它們是在能夠
# 執行那些目標的機器上寫成的。在 Mac 上，這使得不帶旗標的指令預設就是錯的：
# `zsh testapp/test.zsh P8` 會解析為 `both`、去呼叫 `wsl.exe`，然後以一個與 P8 毫無關係的理由失敗。
#
# 因此，主機無法驅動的 target 會被替換為它能驅動的。在可行之處仍尊重原宣告的 target，這對 Windows
# 很重要：P8 在該處宣告 `both`，而 `both` 正是對的，因此那台機器上什麼也不會改變。
#
# 明確指定的 target 絕不會被替換。在 Mac 上要求 `--wsl` 會被拒絕，而非悄悄改到別處執行——一個
# 安靜地跑到別的地方去的旗標，比一個直接失敗的旗標更糟。
# ==============================================================================
host_platform() {
    # Same classification ui-lock.zsh uses, so the two cannot disagree about
    # what machine this is.
    # 與 ui-lock.zsh 採用相同的分類方式，兩者對「這是哪一台機器」不會有分歧。
    case "$(uname -s 2>/dev/null || printf unknown)" in
        Darwin) printf 'macos' ;;
        MINGW*|MSYS*|CYGWIN*) printf 'windows' ;;
        *) printf 'unknown' ;;
    esac
}

# `wsl` and `both` drive WSL through `wsl.exe`, so they need a Windows host
# rather than a Linux one -- running this from inside WSL, or on plain Linux,
# is not the same thing. `ios` and `android` delegate to scripts that already
# refuse to run anywhere but macOS.
# `wsl` 與 `both` 是透過 `wsl.exe` 驅動 WSL，因此需要的是 Windows 主機而非 Linux 主機——從 WSL
# 內部或在一般 Linux 上執行並非同一回事。`ios` 與 `android` 則委派給本就拒絕在 macOS 以外執行的
# 腳本。
case "$(host_platform)" in
    macos)
        host_targets=(macos ios android)
        host_default="macos"
        ;;
    windows)
        host_targets=(windows wsl both)
        host_default="windows"
        ;;
    *)
        # Unknown host: assume nothing and change nothing. A wrong guess here
        # would send a run to a platform the caller never asked for.
        # 未知主機：不做任何假設，也不做任何更動。此處猜錯會把一次執行送往呼叫者從未要求的平台。
        host_targets=()
        host_default=""
        ;;
esac

if [ -n "$device_name" ] && [[ "$target" != "ios" && "$target" != "android" ]]; then
    printf -- '--device applies to --ios and --android only; target is "%s".\n' "$target" >&2
    exit 64
fi

if [ -n "$host_default" ] && [[ ! " ${host_targets[*]} " == *" $target "* ]]; then
    if [ "$target_explicit" -eq 1 ]; then
        printf 'Target "%s" cannot run on this host (%s).\n' "$target" "$(host_platform)" >&2
        printf 'Available here: %s\n' "${host_targets[*]}" >&2
        exit 64
    fi
    printf '==> %s defaults to "%s"; running "%s" on this host\n' \
        "$app" "$target" "$host_default"
    target="$host_default"
fi

# A bare `--actionfile` is looked up here, after the host replaced a declared target
# it cannot drive: looked up while the options were read, a TEST_TARGET of `both` on a
# Mac took the file from actions/wsl (2026-11-26), and a later --macos came too late
# as well. `|| exit`: default_action_file exits when it finds no file, and inside $( )
# that only left the subshell, so the run went on with no action file at all.
# 不帶路徑的 `--actionfile` 在這裡才查找，也就是主機替換掉無法驅動的宣告 target 之後：在讀選項時就查找，
# Mac 上 TEST_TARGET 為 `both` 會從 actions/wsl 取檔(2026-11-26),之後才出現的 --macos 也來不及。
# `|| exit`:default_action_file 找不到檔案時會結束，但在 $( ) 裡只結束子 shell,執行便在沒有動作檔的情況下繼續。
if [ "$action_file_default" -eq 1 ]; then
    action_file="$(default_action_file)" || exit $?
fi

if [ "$render_explicit" -eq 1 ] && [[ "$target" != "wsl" && "$target" != "both" ]]; then
    printf -- '-render applies to WSLg GtkBackend only; target is "%s".\n' "$target" >&2
    exit 64
fi

# Takes a screenshot and says so when it does not.
#
# The call sites used to end in `|| true`, which was accurate while
# screenshot.zsh exited 0 whatever happened -- it could not fail, so there was
# nothing to swallow. It can now: 1 when it produced no image, 3 when the host
# has no capture path at all, 4 when it wrote an image and then rejected it on
# content. `|| true` would discard exactly the signal that was missing before.
#
# The run is not aborted. A screenshot is evidence, not the assertion, and a
# window that rendered and logged its diagnostics is still worth reading. But
# the failure is announced where it happens and counted for the summary, so a
# run that produced no pictures cannot look like one that did.
#
# WHY THIS FUNCTION LOOKS FOR THE FILE.
#
# It did not, and that is the bug it now exists to prevent. The message read
# "screenshot.zsh exited %d and produced no image" for every non-zero code that
# was not 3 -- an inference from an exit status, never a look at the disk.
#
# Measured 2026-09-07: a WSLg sweep recorded 47 rows as "screenshot.zsh produced
# no image". The images existed. 56 PNGs were written that day, none zero-byte,
# 1796..3505 bytes. The wincap log beside one of them reads
#
#     window: [WARN:COPY MODE] P11 sliders, scrollbars and pickers (Ubuntu)
#     size: 788x649  exstyle: 0x80100
#     PrintWindow: true  non-black: 19922/511412 (3.8%)
#
# The picture was taken and it was 96.2% black. Since todo #77 made wincap judge
# content by a non-black FRACTION rather than by any single surviving pixel, a
# capture that succeeds mechanically and comes back mostly black exits non-zero,
# and the old message then said the opposite of what had happened.
#
# The two states need opposite responses. "No image" points at the capture tool,
# the window handle, the host. "Image rejected on content" points at rendering:
# the same app, the same 788x649 window, software-rendered minutes later,
# measures 92.1% non-black. In this instance the wrong message hid a host-level
# EGL fault and several investigation steps went into asking whether
# screenshot.zsh was broken, while 56 PNGs sat on disk contradicting its report.
#
# 擷取畫面；若未能擷取，就明白說出來。
#
# 各呼叫點原本以 `|| true` 結尾，而在 screenshot.zsh 無論如何都回傳 0 的年代，那是準確的——它不
# 可能失敗，因此也沒有什麼可被吞掉。現在它會失敗了：未產生影像時回傳 1，主機根本沒有擷取路徑時
# 回傳 3，寫出影像後才因內容否決時回傳 4。`|| true` 會恰好丟棄那個先前一直欠缺的訊號。
#
# 執行不會因此中止。截圖是證據而非斷言，一個已完成繪製並寫下診斷的視窗仍然值得閱讀。但失敗會在
# 它發生之處被公告，並計入摘要——如此一來，一次沒有產出任何圖片的執行，就不會看起來像有產出。
#
# 本函式為何要去找那個檔案。
#
# 它原本不找，而那正是它如今存在所要防止的錯誤。除 3 以外的每一個非零結束碼，訊息都寫成
# 「screenshot.zsh exited %d and produced no image」——那是從結束碼推論出來的，從未看過磁碟一眼。
#
# 2026-09-07 實測：一次 WSLg sweep 記下 47 列「screenshot.zsh produced no image」。影像是存在的。
# 那天寫出 56 張 PNG，沒有任何一張是零位元組，介於 1796 至 3505 位元組。其中一張旁邊的 wincap
# 日誌寫著上方那三行。
#
# 照片拍到了，而它 96.2% 是黑的。自 todo #77 讓 wincap 改以非黑像素的**比例**判定內容（而非只看
# 有沒有任何一個像素活下來）之後，一次機械上成功、回來卻幾乎全黑的擷取會以非零結束，而舊訊息說的
# 正好與實際發生的事相反。
#
# 這兩種狀態需要的是相反的回應。「沒有影像」指向擷取工具、視窗 handle、主機；「影像因內容被否決」
# 指向繪製：同一支 app、同一個 788x649 視窗，數分鐘後改以軟體繪製，量到 92.1% 非黑。在該次事件中，
# 錯誤的訊息掩蓋了一個主機層級的 EGL 故障，好幾個調查步驟花在追問 screenshot.zsh 是不是壞了，而
# 56 張 PNG 就躺在磁碟上反駁著它自己的回報。
screenshot_failures=0
# How many captures were attempted, and whether WSLg's copy mode was seen; read at
# the bottom of this file. 嘗試擷取的次數，以及是否見到 WSLg 的 copy mode;於本檔最底端讀取。
screenshot_attempts=0
copy_mode_seen=0
# Replays that did not run to the end; read at the bottom of this file.
# 沒有跑完的重放次數；在本檔最底端讀取。
replay_failures=0
# `# expect: log-contains` lines not met; see check_expectation.
# 未達成的 `# expect: log-contains` 行數；見 check_expectation。
expect_failures=0
# The final screenshot, for `# expect: pixel` lines; see capture. / 最後一張截圖，供 `# expect: pixel` 行使用；見 capture。
last_shot=""

# Minimises every titled window on this desktop before an app is launched (the
# user's rule, 2026-10-08: "Shrink all windows before testing"). A maximised
# terminal or browser in front takes the clicks and the foreground, and the
# result reads as the app's fault. winmin minimises -- never closes -- so each
# window can be restored by whoever owns it; `winmin.exe --restore` undoes it.
# 啟動 app 之前，把此桌面上每個有標題的視窗最小化(使用者 2026-10-08 的規則:「測試前把所有視窗縮小」)。
# 前方一個最大化的終端機或瀏覽器會搶走點擊與前景，結果看起來像是 app 的錯。winmin 只最小化、絕不關閉，
# 所以每個視窗都能由它的主人還原；`winmin.exe --restore` 可撤銷。
clear_desktop_windows() {
    local winmin="$script_dir/helper/bin/winmin.exe"
    local source="$script_dir/winmin.swift"
    # Built here when missing or older than its source, as touch_gesture.zsh
    # does for its tool. helper/bin is not tracked, so a fresh checkout had no
    # winmin.exe, and every run printed "NOT minimised" and went on with the
    # desktop as it was (found 2026-10-29: helper/bin held no winmin.exe).
    # About 9 s with swiftc -O.
    # 不存在或比原始碼舊時在此建置，與 touch_gesture.zsh 對其工具的做法相同。helper/bin 不受版本控制，
    # 所以新的 checkout 沒有 winmin.exe,每次執行都印出「NOT minimised」並照桌面原樣繼續(2026-10-29 發現：
    # helper/bin 裡沒有 winmin.exe)。swiftc -O 約需 9 秒。
    if [[ -f "$source" && ( ! -x "$winmin" || "$source" -nt "$winmin" ) ]]; then
        printf '==> Desktop: building %s\n' "${winmin:t}"
        mkdir -p "${winmin:h}"
        swiftc -O "$source" -o "$winmin" >/dev/null 2>&1 \
            || printf '!! Desktop: swiftc could not build %s\n' "${winmin:t}" >&2
    fi
    if [ ! -x "$winmin" ]; then
        printf '==> Desktop: %s missing; windows NOT minimised\n' "${winmin:t}"
        return 0
    fi
    "$winmin" --clear >/dev/null 2>&1 || true
    printf '==> Desktop: minimised every window\n'
}
capture() {
    # errexit and pipefail are off for this function alone. The screenshot is
    # deliberately allowed to fail, and the pipeline below exists so that
    # screenshot.zsh's output can be BOTH streamed to the terminal as it happens
    # -- `ensure_wincap` can run swiftc, which is not something to hide behind a
    # silent buffer -- and read back afterwards. Under `set -e -o pipefail` a
    # non-zero screenshot.zsh would end the run at the pipe. `localoptions`
    # restores both options when the function returns.
    # 僅在本函式內關閉 errexit 與 pipefail。截圖本來就允許失敗，而下方的 pipeline 存在的理由是：
    # screenshot.zsh 的輸出既要在發生當下就串流到終端（`ensure_wincap` 可能會跑 swiftc，那不該被
    # 藏在一個安靜的緩衝區後面），事後又要能被讀回來。在 `set -e -o pipefail` 之下，非零的
    # screenshot.zsh 會在管線處直接結束整個執行。`localoptions` 會在函式返回時把兩個選項還原。
    setopt localoptions noerrexit nopipefail

    local rc out tmp reject_line rejected_png fraction
    tmp="$(mktemp)"
    zsh "$script_dir/screenshot.zsh" "$@" 2>&1 | tee "$tmp"
    # `pipestatus[1]`, not `$?`: `$?` here is tee's, and tee succeeds whatever
    # screenshot.zsh did.
    # 用 `pipestatus[1]` 而非 `$?`：此處的 `$?` 是 tee 的，而無論 screenshot.zsh 發生什麼事，
    # tee 都會成功。
    rc="${pipestatus[1]}"
    out="$(cat "$tmp" 2>/dev/null || true)"
    rm -f "$tmp"
    # Not `status`. That is one of zsh's special parameters -- a read-only alias
    # for $? -- so `local status=$?` aborts the run with
    # "capture:2: read-only variable: status". The same family as `path`,
    # `options` and `watch`; this file's own notes warn about it, and the warning
    # was still not enough to avoid it.
    # 不用 `status`。它是 zsh 的特殊參數之一——`$?` 的唯讀別名——因此 `local status=$?` 會以
    # 「capture:2: read-only variable: status」中止執行。與 `path`、`options`、`watch` 同一族；
    # 本檔自身的註解已提出警告，而該警告仍不足以讓人避開它。
    screenshot_attempts=$(( screenshot_attempts + 1 ))
    # The final screenshot is the last one that succeeded, for `# expect: pixel` lines;
    # a failed or rejected capture leaves none. / 最後一張成功的截圖，供 `# expect: pixel`
    # 行使用；擷取失敗或被否決時不留下任何一張。
    last_shot=""
    if [ "$rc" -eq 0 ]; then
        local -a written
        written=("$script_dir/output/screenshots/${@[-1]}"-*.png(Nom[1]))
        last_shot="${written[1]:-}"
        return 0
    fi

    screenshot_failures=$(( screenshot_failures + 1 ))
    # WSLg marks a window it can only copy, not share, in the title wincap prints.
    # Said here by name: "0.0% non-black" alone reads like an app that drew nothing.
    # WSLg 對只能複製、無法共享的視窗，會在 wincap 印出的標題上標記。在這裡直接點名:
    # 單看「0.0% non-black」會像是 app 什麼都沒畫。
    if printf '%s\n' "$out" | grep -q 'WARN:COPY MODE'; then
        copy_mode_seen=1
        printf '!! the window title carries [WARN:COPY MODE]: WSLg is not sharing window content\n' >&2
        printf '!! with Windows, so every capture is black whatever the app drew.\n' >&2
        printf '!! 視窗標題帶有 [WARN:COPY MODE]:WSLg 沒有把視窗內容共享給 Windows,不論 app 畫了什麼，擷取都是黑的。\n' >&2
    fi

    # The fraction is taken from what wincap already measured, not recomputed
    # here. wincap counts the non-black pixels itself and prints the count into
    # the `*-wincap.log` it leaves beside the capture; screenshot.zsh echoes that
    # log to stderr with a `wincap: ` prefix and repeats the fraction on its own
    # rejection line. Recomputing it would need an image decoder this script does
    # not have, and would risk disagreeing with the number in the log.
    #
    # `tail -1` on both: a run takes an early capture and a final one, so the
    # last occurrence is the one this message is about.
    #
    # 比例取自 wincap 已經量好的數值，不在此重新計算。wincap 自行計數非黑像素，並把結果印進它留在
    # 擷取檔旁邊的 `*-wincap.log`；screenshot.zsh 會以 `wincap: ` 前綴把該日誌回顯到 stderr，並在
    # 自己的否決訊息行上再寫一次比例。重新計算需要本腳本沒有的影像解碼器，而且有與日誌裡的數字互相
    # 矛盾的風險。
    #
    # 兩者都取 `tail -1`：一次執行會拍早期與最終兩張，最後出現的那一筆才是本訊息所指的那一次。
    reject_line="$(printf '%s\n' "$out" | grep 'rejected on content' | tail -1 || true)"
    fraction="$(printf '%s\n' "$out" \
        | grep -oE 'non-black: [0-9]+/[0-9]+ \([0-9.]+%\)' | tail -1 || true)"
    rejected_png=""
    if [ -n "$reject_line" ]; then
        rejected_png="${reject_line##*-- kept at }"
    fi

    # The disk is asked, not the exit code. That is the whole point: an exit code
    # says a step failed, a file says whether a picture exists.
    # 這裡問的是磁碟，不是結束碼。這正是重點所在：結束碼說的是某個步驟失敗了，檔案說的才是究竟有
    # 沒有一張圖。
    if [ -n "$rejected_png" ] && [ -f "$rejected_png" ]; then
        printf '!! screenshot rejected on content: an image WAS written -- %s\n' \
            "${fraction:-non-black: unmeasured}" >&2
        printf '!! screenshot rejected on content: the file is %s\n' "$rejected_png" >&2
        printf '!! The window was found, but this capture contains no usable window content.\n' >&2
        printf '!! This alone cannot distinguish an application rendering fault from a stale\n' >&2
        printf '!! WSLg bridge or a capture-API limitation. Check the capture method and renderer log.\n' >&2
        printf '!! 已找到視窗，但這次擷取沒有可用的視窗內容。單靠黑圖無法區分 app 繪製故障、\n' >&2
        printf '!! WSLg bridge 過期或 capture API 限制；請一併檢查 capture method 與 renderer log。\n' >&2
        return 0
    fi

    case "$rc" in
        3) printf '!! no screenshot: this host has no capture path (screenshot.zsh exited 3)\n' >&2 ;;
        4) printf '!! no screenshot: screenshot.zsh exited 4, so it wrote an image and rejected it,\n' >&2
           printf '!! but %s is not on disk now -- something removed it between the two.\n' \
               "${rejected_png:-the file it named}" >&2 ;;
        *) printf '!! no screenshot: screenshot.zsh exited %d and no image file was written\n' "$rc" >&2 ;;
    esac
    return 0
}

showtime() {
    local label="$1"

    if [ "$showtime_seconds" -le 0 ]; then
        return 0
    fi

    printf '==> Showtime: keeping %s open for %ss after render\n' "$label" "$showtime_seconds"
    printf '    You can inspect or interact with the window now; final screenshot follows.\n'
    sleep "$showtime_seconds"
    wait_for_replay_end
}

# Showtime is a fixed number of seconds, and a replay can need more: a WinUI
# click became ~100 ms longer when buttonless moves became stepped SendInput
# (2026-10-21), and P92's 66-row file, run with showtime = its sleeps + 3 s,
# was closed before its last row -- rc 6, "did not replay to the end", for a
# replay that was merely slow. So after showtime, while the app's own log has
# neither `-actionfile: replayed` nor `-actionfile: failed`, keep the window up,
# for at most TEST_REPLAY_GRACE_SECONDS (default 120) more. A replay that is
# really stuck still ends in rc 6, after the grace, and the extra wait is
# printed so it is never silent. No log on this machine (a WSL run launched
# from Windows keeps it inside WSL) means no wait, as before.
# showtime 是固定秒數，而重放可能需要更久:沒按鍵的移動改為分段 SendInput 後，WinUI 每次點擊多約 100 ms
# (2026-10-21),P92 那份 66 列的檔以「sleep 總和 + 3 秒」的 showtime 執行，最後一列之前就被關掉——rc 6、「沒有
# 重放到結尾」,其實只是慢。所以 showtime 之後，只要 app 自己的紀錄裡還沒有 `-actionfile: replayed` 或
# `-actionfile: failed`,就讓視窗留著，最多再等 TEST_REPLAY_GRACE_SECONDS(預設 120)秒。真正卡住的重放在寬限期後
# 仍以 rc 6 結束，多等的時間也會印出，絕不無聲。本機沒有紀錄(從 Windows 啟動的 WSL 執行把它留在 WSL 裡)就不等，與以前相同。
wait_for_replay_end() {
    [ -n "${action_file:-}" ] || return 0
    # `out` is unset on the WSL path (set -u stopped every WSL run with
    # "out: parameter not set", 2026-10-21). Run inside WSL, the launcher's log
    # is in the WSL checkout's output folder; run from Windows, it is not on
    # this machine, so there is no wait.
    # WSL 路徑上沒有 `out`(set -u 讓每次 WSL 執行都以「out: parameter not set」中止,2026-10-21)。在 WSL 內執行時，
    # 紀錄在 WSL checkout 的 output 資料夾;從 Windows 執行時它不在本機，所以不等。
    local dir="${out:-}"
    if [ -z "$dir" ] && [[ "$OSTYPE" == linux* ]] && [ -d "$HOME/proj/swift-cross-ui/testapp/output" ]; then
        dir="$HOME/proj/swift-cross-ui/testapp/output"
    fi
    [ -n "$dir" ] || return 0
    local log="$dir/$actionfile_log"
    [ -f "$log" ] || return 0
    local limit="${TEST_REPLAY_GRACE_SECONDS:-120}" waited=0
    while ! grep -aqE -- '-actionfile: (replayed|failed)' "$log" 2>/dev/null; do
        if [ "$waited" -ge "$limit" ]; then
            printf '!! the replay was still running %ss after showtime; closing anyway\n' "$waited" >&2
            return 0
        fi
        if [ "$waited" -eq 0 ]; then
            printf '==> Replay not finished when showtime ended; waiting up to %ss more\n' "$limit"
        fi
        sleep 1
        waited=$((waited + 1))
    done
    if [ "$waited" -gt 0 ]; then
        printf '==> Replay finished %ss after showtime\n' "$waited"
    fi
}

kill_existing() {
    printf '==> Closing any running %s\n' "$app"

    if [ "$target" = "macos" ]; then
        # Both names. A bundled run is a process called debugTarget whatever Pn
        # it is -- that is the bundle's identity, not the app's -- so `pkill -x
        # $app` alone would leave a previous run alive and the next one would
        # screenshot the wrong window.
        # 兩個名稱都要。經 bundle 的執行，無論是哪一支 Pn，行程名都是 debugTarget——那是 bundle
        # 的身分而非 app 的——因此僅用 `pkill -x $app` 會讓前一次執行存活下來，而下一次執行就會
        # 截到錯的視窗。
        pkill -TERM -x "$app" 2>/dev/null || true
        pkill -TERM -x debugTarget 2>/dev/null || true
        printf '    macOS: clear\n'
        return 0
    fi

    # Every backend variant, not just the one about to run. A leftover build of
    # the OTHER backend is the dangerous one: it holds a window with the same
    # title, and `screenshot.zsh -w` matches by title, so the capture comes back
    # looking perfectly good while photographing the wrong process. That
    # happened on 2026-09-02 -- a WSLg P43 was still up and the "WinUI" capture
    # was really the GTK one, identical down to the title bar.
    #
    # 清掉每一個 backend 變體，而不只是即將執行的那一個。殘留的「另一個 backend」才是危險的：
    # 它持有一個標題相同的視窗，而 `screenshot.zsh -w` 是依標題比對的，於是截圖看起來完全正常，
    # 拍到的卻是錯的 process。2026-09-02 就發生過——一個 WSLg 的 P43 還開著，那張「WinUI」截圖
    # 其實是 GTK 的，連標題列都一模一樣。
    local still_running=()
    for image in "$app.exe" "$app-WinUI.exe" "$app-gtk4.exe"; do
        if MSYS2_ARG_CONV_EXCL='*' tasklist.exe /NH /FI "IMAGENAME eq $image" 2>/dev/null \
            | grep -qi "$image"; then
            MSYS2_ARG_CONV_EXCL='*' taskkill.exe /F /IM "$image" >/dev/null 2>&1 || true
        fi
        if MSYS2_ARG_CONV_EXCL='*' tasklist.exe /NH /FI "IMAGENAME eq $image" 2>/dev/null \
            | grep -qi "$image"; then
            still_running+=("$image")
        fi
    done
    if [ ${#still_running[@]} -gt 0 ]; then
        printf '    WARNING: still running on Windows: %s\n' "${still_running[*]}"
    else
        printf '    Windows: clear\n'
    fi

    MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- zsh -lc \
        "pkill -x $app 2>/dev/null; sleep 1; pgrep -ax $app || printf '    WSLg: clear\n'" \
        2>/dev/null || true
}

# Reads $events_dir, and takes no argument.
#
# It used to be passed the output directory, because that is where the app was
# launched from and therefore where it wrote. Since SCUI_DEBUG_EVENTS_DIR the two
# are different directories, and a marker wait pointed at the wrong one does not
# fail -- it times out, which reads as an app that never rendered.
# 讀取 $events_dir，且不接受引數。
#
# 它原本會收到 output 目錄，因為那既是 app 的啟動處、也就是它的寫入處。自從有了
# SCUI_DEBUG_EVENTS_DIR，兩者已是不同的目錄；而指錯目錄的等待不會報錯——它會逾時，讀起來就像
# 這支 app 從未完成繪製。
wait_for_marker_windows() {
    local waited=0

    if [ -z "$marker" ]; then
        printf '==> No render marker configured; using screenshot timing\n'
        return 0
    fi

    printf '==> Waiting for "%s"' "$marker"
    while [ "$waited" -lt "$timeout_seconds" ]; do
        if [ -f "$events_dir/$log_name" ] \
            && grep -q "$marker" "$events_dir/$log_name" 2>/dev/null; then
            printf ' -- rendered after %ss\n' "$waited"
            return 0
        fi
        # The action-file log too: an app that print()s its marker writes it to
        # stdout, which reaches that log (and nowhere else on WinUI) only when a
        # file is replayed. P116's "appear-to-hop" was there and test.zsh still
        # timed out and captured `-timeout`, so a sweep found no final capture
        # (2026-11-15).
        # 也讀動作檔 log:以 print() 印出標記的 app 寫到 stdout,只有重放檔案時 stdout 才會進到那份 log(WinUI 上別無他處)。
        # P116 的「appear-to-hop」就在那裡,test.zsh 卻仍然逾時並擷取 `-timeout`,sweep 因此找不到最終擷圖(2026-11-15)。
        if [ -n "${action_file:-}" ] && [ -f "$script_dir/output/$actionfile_log" ] \
            && grep -aq "$marker" "$script_dir/output/$actionfile_log" 2>/dev/null; then
            printf ' -- rendered after %ss\n' "$waited"
            return 0
        fi
        sleep 1
        waited=$((waited + 1))
        printf '.'
    done

    printf '\n==> Timed out after %ss\n' "$timeout_seconds"
    return 1
}

wait_for_marker_wsl() {
    local waited=0

    if [ -z "$marker" ]; then
        printf '==> No render marker configured; using screenshot timing\n'
        return 0
    fi

    printf '==> Waiting for "%s"' "$marker"
    while [ "$waited" -lt "$timeout_seconds" ]; do
        if MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- zsh -lc \
            "grep -q '$marker' $wsl_events_dir/$log_name 2>/dev/null"; then
            printf ' -- rendered after %ss\n' "$waited"
            return 0
        fi
        sleep 1
        waited=$((waited + 1))
        printf '.'
    done

    printf '\n==> Timed out after %ss\n' "$timeout_seconds"
    return 1
}

# Reads `# expect: log-contains <text>` from the action file and looks for that
# text, with grep -F, in what THIS run wrote: the replay log and the app's
# events log, both emptied before the launch, and TEST_EXTRA_LOG. The Windows
# runner used to ignore the line, so a file whose clicks had gone stale still
# exited 0: P20's coordinates were about 40 px off on both backends and nothing
# said so (2026-11-14). The states are sweep-test/sweep_drive.zsh's: MET; UNMET,
# the app logged something but not that (counted, exit 8 at the end); UNCHECKED,
# the app wrote no events log to look in (said, not failed: an app run without
# --debug writes none). Only log-contains: the other kinds are judged from a
# capture or an exit, which this runner leaves to the reader.
# 從動作檔讀出 `# expect: log-contains <文字>`,以 grep -F 在「這次執行」寫出的東西裡找：重放 log 與 app 的事件
# log(兩者在啟動前都已清空),以及 TEST_EXTRA_LOG。Windows 的執行器過去忽略這一行，所以點擊座標已過時的檔案仍以 0
# 結束:P20 的座標在兩個 backend 上都偏了約 40 px,卻沒有任何訊息(2026-11-14)。狀態沿用
# sweep-test/sweep_drive.zsh:MET;UNMET,app 有記東西但沒有那一行(計數，最後 exit 8);UNCHECKED,app 沒有寫出
# 事件 log 可找(只說明、不判失敗：沒加 --debug 的 app 不寫)。只處理 log-contains:其他種類要看截圖或結束碼，
# 本執行器交給讀者判斷。
# The screen every desktop action-file run assumes (2026-11-14, the user's rule:
# CI and local runs must replay on the same resolution). Frame-relative
# coordinates are in points, so the point size decides whether the window fits and
# where a fitted window sits, and the scale decides the captures' pixels, which
# the files are judged by. Read from the replay's own "window at" line
# (AppKitSynthesiser). A mismatch fails the run on CI (exit 9) and is a warning
# locally, where a Retina display is common: this Mac ran at 2x on 11-13.
# 每次桌面動作檔執行所假設的螢幕(2026-11-14,使用者的規則:CI 與本機要在同一解析度上重放)。相對外框的座標以點為單位，
# 所以點的大小決定視窗放不放得下、放下之後在哪裡；縮放比例決定截圖的像素，而檔案是靠截圖判定的。讀自重放自己的
# 「window at」那一行(AppKitSynthesiser)。不符時,CI 上判失敗(exit 9),本機只警告：本機常是 Retina,11-13 這台 Mac 就是 2x。
replay_screen_macos="${SCUI_REPLAY_SCREEN:-1920x1080 scale 1}"
screen_failures=0
# Every action-file run opens its window at (32, 32) from the work area (the user's rule, 2026-11-14).
# GTK on macOS centred all of its windows and nothing said so until the user saw it (2026-12-22), so a
# replay that reports another place now fails, on CI (exit 9) and locally. A log can name a second
# window, such as a sheet; one line at (32, 32) is enough. $1: the pattern that means "at (32, 32)".
# 每次動作檔執行，視窗都開在距工作區 (32, 32) 處(使用者的規則,2026-11-14)。macOS 上的 GTK 把視窗全部置中，直到使用者
# 看見才發現(2026-12-22),所以現在回報其他位置的重放會判失敗,CI(exit 9)與本機皆然。紀錄可能提到第二個視窗(例如 sheet),
# 有一行在 (32, 32) 就夠。$1:代表「在 (32, 32)」的樣式。
check_window_place() {
    local log="$script_dir/output/$actionfile_log" seen
    if grep -aqE "$1" "$log" 2>/dev/null; then
        printf '==> window: opened at (32, 32)\n'
        return 0
    fi
    seen="$(grep -aoE 'window at \([-0-9, ]*\)|the window is maximised|could not move the window.*' "$log" 2>/dev/null | head -1 || true)"
    if [ -z "$seen" ]; then
        printf '==> window: UNCHECKED -- the replay did not report its place\n'
    elif [[ "$seen" == *maximised* ]]; then
        printf '==> window: maximised, left where it opened\n'
    else
        printf '!! window: %s, but every action-file run opens at (32, 32)\n' "$seen" >&2
        screen_failures=$((screen_failures + 1))
    fi
    return 0
}

check_screen_macos() {
    [ -n "$action_file" ] || return 0
    local placed
    placed="$(grep -ao 'window at .* screen [0-9]*x[0-9]* scale [0-9]*' "$script_dir/output/$actionfile_log" 2>/dev/null | tail -1 || true)"
    if [ -z "$placed" ]; then
        printf '==> screen: UNCHECKED -- the replay did not report its window\n'
    elif [[ "$placed" == *"screen $replay_screen_macos" ]]; then
        printf '==> screen: %s, as the action files assume\n' "$replay_screen_macos"
    elif [ -n "${CI:-}" ]; then
        printf '!! screen: %s, but the action files assume %s\n' "${placed##* screen }" "$replay_screen_macos" >&2
        screen_failures=$((screen_failures + 1))
    else
        printf '!! screen: %s, but the action files assume %s; captures will not match CI (a failure there)\n' "${placed##* screen }" "$replay_screen_macos" >&2
    fi
    check_window_place 'window at \(32, 32\)'
    return 0
}

# The screen every Windows desktop action-file run assumes (the user's rule,
# 2026-11-14: CI and local replay at the same resolution). The files in
# testapp/actions/win were measured on this machine, 1920x1080 at 125%: WinUI's
# frame DIPs and GTK's frame pixels at layout scale 1 both move with the scale,
# and a 911-px-high window (P2) does not fit a smaller screen. Read from
# Win32Synthesiser's "screen WxH scale S" line. A mismatch fails the run on CI
# (exit 9, as check_screen_macos) and warns locally. SCUI_REPLAY_SCREEN overrides.
# 每次 Windows 桌面動作檔執行所假設的螢幕(使用者的規則,2026-11-14:CI 與本機在同一解析度上重放)。testapp/actions/win
# 的檔案是在這台機器上量的,1920x1080、125%:WinUI 的外框 DIP 與 GTK 在 layout scale 1 下的外框像素都隨縮放改變，而 911 px
# 高的視窗(P2)放不進較小的螢幕。讀自 Win32Synthesiser 的「screen WxH scale S」那一行。不符時,CI 上判失敗(exit 9,與
# check_screen_macos 相同),本機只警告。SCUI_REPLAY_SCREEN 可覆寫。
replay_screen_windows="${SCUI_REPLAY_SCREEN:-1920x1080 scale 1.25}"
check_screen_windows() {
    [ -n "$action_file" ] || return 0
    local seen
    seen="$(grep -ao 'screen [0-9]*x[0-9]* scale [0-9.]*' "$script_dir/output/$actionfile_log" 2>/dev/null | tail -1 || true)"
    if [ -z "$seen" ]; then
        printf '==> screen: UNCHECKED -- the replay did not report its screen\n'
    elif [ "$seen" = "screen $replay_screen_windows" ]; then
        printf '==> screen: %s, as the action files assume\n' "$replay_screen_windows"
    elif [ -n "${CI:-}" ]; then
        printf '!! screen: %s, but the action files assume %s\n' "${seen#screen }" "$replay_screen_windows" >&2
        screen_failures=$((screen_failures + 1))
    else
        printf '!! screen: %s, but the action files assume %s; captures will not match CI (a failure there)\n' \
            "${seen#screen }" "$replay_screen_windows" >&2
    fi
    check_window_place 'window opened at \(32, 32\)|moved the window to \(32, 32\)'
    return 0
}

# The screen every WSL/Linux action-file run assumes: WSLg's X screen here,
# 1920x1080 at 96 dpi, which is also what CI's Xvfb must be given
# (`-screen 0 1920x1080x24`; its default is 640x480). Read through WSL from
# XdotoolSynthesiser's "screen WxH scale S" line; a mismatch fails on CI (exit 9)
# and warns locally, as check_screen_windows. SCUI_REPLAY_SCREEN overrides.
# 每次 WSL/Linux 動作檔執行所假設的螢幕：這裡 WSLg 的 X 螢幕,1920x1080、96 dpi,CI 的 Xvfb 也必須設成這樣
# (`-screen 0 1920x1080x24`;它的預設是 640x480)。經由 WSL 讀取 XdotoolSynthesiser 的「screen WxH scale S」那一行；
# 不符時 CI 上判失敗(exit 9),本機只警告，與 check_screen_windows 相同。SCUI_REPLAY_SCREEN 可覆寫。
replay_screen_wsl="${SCUI_REPLAY_SCREEN:-1920x1080 scale 1}"
check_screen_wsl() {
    [ -n "$action_file" ] || return 0
    local seen
    seen="$(MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- zsh -lc \
        "grep -ao 'screen [0-9]*x[0-9]* scale [0-9.]*' ~/proj/swift-cross-ui/testapp/output/$actionfile_log 2>/dev/null | tail -1" \
        | tr -d '\r' || true)"
    if [ -z "$seen" ]; then
        printf '==> screen: UNCHECKED -- the replay did not report its screen\n'
    elif [ "$seen" = "screen $replay_screen_wsl" ]; then
        printf '==> screen: %s, as the action files assume\n' "$replay_screen_wsl"
    elif [ -n "${CI:-}" ]; then
        printf '!! screen: %s, but the action files assume %s\n' "${seen#screen }" "$replay_screen_wsl" >&2
        screen_failures=$((screen_failures + 1))
    else
        printf '!! screen: %s, but the action files assume %s; captures will not match CI (a failure there)\n' \
            "${seen#screen }" "$replay_screen_wsl" >&2
    fi
    return 0
}

check_expectation() {
    local out="$script_dir/output" expected wrote=0
    [ -n "$action_file" ] || return 0
    expected="$(grep -m1 -E '^# *expect: *log-contains .' "$action_file" 2>/dev/null || true)"
    [ -n "$expected" ] || return 0
    expected="${${expected#*log-contains }%$'\r'}"
    local -a logs
    logs=("$out/$actionfile_log" "$events_dir/$log_name")
    if [ -n "$extra_log" ]; then
        logs+=("$out/$extra_log")
        [ -s "$out/$extra_log" ] && wrote=1
    fi
    [ -s "$events_dir/$log_name" ] && wrote=1
    # grep reads the files itself, not through `cat |`: under pipefail, grep -q leaving at its first
    # match sent cat a SIGPIPE whenever cat had more to write, and the pipeline then read as "not
    # found". P122 on CI logged "P122 PASS" and was failed as UNMET (run 45305533525); with small
    # files it happened 5 times in 2000 here, with a 400 KB second file every time.
    # 由 grep 自己讀檔，不經 `cat |`:在 pipefail 之下,grep -q 一找到就離開，若 cat 還有東西要寫就會收到 SIGPIPE,整條管線
    # 便讀成「沒找到」。CI 上 P122 記下了「P122 PASS」卻被判 UNMET(run 45305533525);本機以小檔案 2000 次中出現 5 次，
    # 第二個檔案 400 KB 時每次都出現。
    if grep -saqF -- "$expected" "${logs[@]}"; then
        printf '==> expect: MET -- the run logged "%s"\n' "$expected"
    elif [ "$wrote" -eq 1 ]; then
        printf '!! expect: UNMET -- the run never logged "%s"\n' "$expected" >&2
        expect_failures=$((expect_failures + 1))
    else
        printf '==> expect: UNCHECKED -- no events log to look for "%s" in (run with --debug)\n' "$expected"
    fi
    return 0
}

# `# expect: process-exits`: the file passes only if the app ended itself during the replay. The proof is the
# line ActionFileReplay writes from atexit; a crash, a kill or a window that stayed open writes none.
# sweep_desktop.zsh reads the same line. Sets app_ended_as_expected, read by the screenshot check at the end.
# `# expect: process-exits`:app 在重放期間自己結束才算通過。依據是 ActionFileReplay 由 atexit 寫出的那一行；
# 當掉、被結束、或視窗沒有關閉都不會寫。sweep_desktop.zsh 讀的是同一行。設定 app_ended_as_expected,供最後的截圖檢查讀取。
app_ended_as_expected=0
check_process_exit() {
    [ -n "$action_file" ] || return 0
    grep -qE '^# *expect: *process-exits' "$action_file" 2>/dev/null || return 0
    if grep -aqE -- '-actionfile: .*the app exited during action' "$script_dir/output/$actionfile_log" 2>/dev/null; then
        app_ended_as_expected=1
        printf '==> expect: MET -- the app ended itself\n'
    else
        printf '!! expect: UNMET -- the app did not end itself\n' >&2
        expect_failures=$((expect_failures + 1))
    fi
    return 0
}

# `# expect: pixel` lines, judged against the final screenshot by
# test_support/png_pixel.py --expect, which holds the forms: `X,Y R,G,B TOL NAME` (each
# channel within TOL), and `X,Y alpha<=T NAME` (see-through: these captures are of the
# window and keep its alpha, so a hole in it reads alpha 0, as AppKit's destinationOut
# does). test_android.zsh, test_ios.zsh and sweep_desktop.zsh --linux call the same
# reader. No final screenshot, or no python to read it with, is UNMET: a colour nobody
# looked at is not a pass. Added for P132, whose layout verdict said PASS while Android
# drew plusDarker as the plain square (2026-12-01).
# 動作檔的 `# expect: pixel` 行，由 test_support/png_pixel.py --expect 對最後一張截圖判定，各種形式都在那裡:
# `X,Y R,G,B TOL 名稱`(逐通道在 TOL 之內)與 `X,Y alpha<=T 名稱`(透明：這些擷圖是視窗本身，保留 alpha,
# 視窗上的洞讀到 alpha 0,與 AppKit 的 destinationOut 相同)。test_android.zsh、test_ios.zsh 與
# sweep_desktop.zsh --linux 呼叫同一個讀取器。沒有最後一張截圖、或沒有 python 可讀，都算 UNMET。
check_pixel_expectations() {
    [ -n "$action_file" ] || return 0
    local expectation pixel_result pixel_status png reader py=""
    if command -v python3 >/dev/null 2>&1; then py=python3
    elif command -v python >/dev/null 2>&1; then py=python; fi
    png="$last_shot"
    reader="$script_dir/test_support/png_pixel.py"
    # A Windows python is handed Windows paths. / Windows 的 python 要給 Windows 路徑。
    if command -v cygpath >/dev/null 2>&1; then
        if [ -n "$png" ]; then png="$(cygpath -m "$png")"; fi
        reader="$(cygpath -m "$reader")"
    fi
    while IFS= read -r expectation; do
        expectation="${expectation%$'\r'}"
        expectation="${expectation#\# expect: pixel }"
        if [ -z "$py" ]; then
            printf '!! expect: UNMET -- %s: no python3 or python to read it\n' "$expectation" >&2
            expect_failures=$((expect_failures + 1))
            continue
        fi
        pixel_status=0
        pixel_result="$("$py" -I "$reader" --expect "$expectation" "$png" 2>&1)" || pixel_status=$?
        if [ "$pixel_status" -eq 0 ]; then
            printf '==> expect: MET -- %s\n' "$pixel_result"
        else
            printf '!! expect: UNMET -- %s\n' "$pixel_result" >&2
            expect_failures=$((expect_failures + 1))
        fi
    done < <(grep -E '^# *expect: *pixel ' "$action_file" 2>/dev/null || true)
    return 0
}

print_summary_windows() {
    local out="$script_dir/output"

    printf '\n==> Windows %s diagnostics\n' "$app"
    # The app's own log from $events_dir; $extra_log is still written by the
    # library into the output directory, so the two paths are not the same.
    # app 自己的 log 取自 $events_dir；$extra_log 仍由函式庫寫入 output 目錄，兩者路徑不同。
    grep -hE "$summary_pattern" "$events_dir/$log_name" ${extra_log:+"$out/$extra_log"} 2>/dev/null \
        | sed "s/^$app [0-9-]* [0-9:]* +0000 //" | sort -u || true
    print_actionfile_report "$out/$actionfile_log"
    # The app's update timings, when SCUI_UPDATE_STATS=1 asked for them: the last
    # cumulative line on its stderr (UpdateTimings.swift).
    # SCUI_UPDATE_STATS=1 要求時，取 app 的更新耗時：它 stderr 上最後一行累計值(UpdateTimings.swift)。
    if [ "${SCUI_UPDATE_STATS:-0}" = 1 ]; then
        update_stats="$(grep -ao "update-stats: [^[:cntrl:]]*" "$out/$actionfile_log" 2>/dev/null | tail -1 || true)"
        printf '==> %s\n' "${update_stats:-update-stats: none reported}"
    else
        # Said, not left out: a run that never measured otherwise reads like an app
        # that never updated (2026-10-05). / 明講：否則「沒在量」看起來就像「app 沒有更新」。
        printf '==> %s\n' "update-stats: off (set SCUI_UPDATE_STATS=1)"
    fi
}

# What the backend said about the replay, if one was asked for.
#
# Printed unconditionally when --actionfile was passed, including when the file
# produced no line at all -- silence there means the app died before the replay
# or the backend never saw the flag, and both look identical to a replay that
# ran and did nothing.
#
# 傳入 --actionfile 時一律印出 backend 對重放的說明，即使該檔案完全沒有產生任何一行——那種沉默
# 代表 app 在重放之前就結束了，或 backend 根本沒看到該旗標，而這兩者與「重放執行了卻毫無作用」
# 在外觀上完全相同。
print_actionfile_report() {
    # `log_path`, not `path`. In zsh `path` is the array tied to `PATH`, so
    # `local path="$1"` -- which is what this line said until 2026-08-27 --
    # replaced the whole of PATH with the name of a log file for the length of
    # this function. Measured: 49 entries outside, one inside, and `command -v`
    # answering NONE for `grep`, `sed` and `zsh` alike. Hashing does not save it
    # either; a grep already run and hashed by print_summary_windows was still
    # not found here.
    #
    # The comment below is kept as it was written, wrong, because what it looks
    # like matters: it is a correct observation ("sed was not on PATH in this
    # context") with the cause missing, and the workaround it justifies was
    # never the fix. With PATH gone, `grep` was not found either, `report` was
    # always empty, and this function printed "no report" for every run it has
    # ever summarised -- including the ones whose replay had worked.
    #
    # What that invalidates is this function's own output, and nothing further:
    # an absent `-actionfile:` line in a test.zsh summary never meant the log
    # was silent. It does not reach testapp/sweep-test/sweep_drive.zsh, which
    # greps those same logs itself, contains no `path` assignment anywhere, and
    # so ran with an intact PATH. That sweep reported `replay ok` for 16 of 17
    # gtk4 apps and no line for every WinUI one -- 16 successes are not
    # something an inert grep can produce, which makes it a controlled
    # comparison rather than an assumption. A retraction that reaches past its
    # evidence costs as much as one that stops short of it.
    #
    # 這裡是 `log_path` 而非 `path`。在 zsh 中 `path` 是與 `PATH` 綁定的陣列，因此
    # `local path="$1"`——直到 2026-08-27 為止這一行都是這樣寫的——會在本函式執行期間，把整個 PATH
    # 換成一個 log 檔的檔名。實測：函式外 49 個項目，函式內剩 1 個，而 `command -v` 對 `grep`、
    # `sed`、`zsh` 一律回答 NONE。命令雜湊也救不了：print_summary_windows 先前已執行並雜湊過的
    # grep，在此處依然找不到。
    #
    # 下方那段註解保留原樣、連同它的錯誤一起，因為「它長什麼樣子」本身很重要：那是一個正確的觀察
    # （「sed 不在此情境的 PATH 上」）卻缺了成因，而它所辯護的替代寫法從來就不是修正。PATH 既然不見了，
    # `grep` 同樣找不到，`report` 永遠是空的，於是本函式對它所摘要過的每一次執行都印出「no report」
    # ——包括那些重放其實成功的執行。
    #
    # 這件事作廢的是**本函式自身的輸出**，僅此而已：test.zsh 摘要中「沒有 `-actionfile:` 這行」，
    # 從來就不代表 log 是空的。它波及不到 testapp/sweep-test/sweep_drive.zsh——那支腳本自己 grep
    # 同一批 log，全檔沒有任何對 `path` 的指派，因此是在 PATH 完好的情況下執行的。該次 sweep 對 17 支
    # gtk4 app 中的 16 支回報 `replay ok`，對每一支 WinUI app 回報 no line——一個從未真正執行的 grep
    # 產不出 16 次成功，因此那是一組對照比較，而非假設。一份超出其證據範圍的撤回，代價與一份不足的
    # 撤回相同。
    local log_path="$1"
    if [ -z "$action_file" ]; then
        return 0
    fi
    printf '==> Action file report\n'

    # Captured and split with zsh's own `${(f)…}` rather than piped through
    # sed. Two reasons, both measured here: `sed` was not on PATH in this
    # context and the function died with `command not found`, and `if grep |
    # sed` tests *sed's* status -- so a grep that found nothing still reported
    # success and printed nothing at all.
    # 以 zsh 自身的 `${(f)…}` 擷取並分行，而非透過管線交給 sed。兩個理由都是在此處實測到的：
    # `sed` 不在此情境的 PATH 上，該函式因而以 `command not found` 中止；而 `if grep | sed`
    # 判斷的是 **sed** 的結束狀態——因此即使 grep 一無所獲，仍會回報成功且什麼都不印。
    # `|| true` because a grep that matches nothing exits 1, and under `set -e`
    # a failed command substitution in an assignment ends the script. The "no
    # report" branch below could not be reached without it -- and that branch is
    # the normal outcome for a WinUI build, whose stdout and stderr are closed
    # before anything can be piped from them. Not noticed earlier only because
    # the line above it was failing first, for the PATH reason described above.
    # 加上 `|| true`：沒有命中的 grep 會以 1 結束，而在 `set -e` 下，指派中失敗的命令替換會終止整個
    # 腳本。少了它，下方的「no report」分支永遠到不了——而那個分支正是 WinUI 建置的正常結果，因為它的
    # stdout 與 stderr 在任何東西能從中導出之前就已被關閉。先前沒發現，只是因為上一行更早就先失敗了，
    # 原因見上方關於 PATH 的說明。
    local report
    local report_source="$log_path"
    report="$(grep -a actionfile "$log_path" 2>/dev/null || true)"
    if [ -z "$report" ]; then
        local replay_log="${log_path:h}/actionfile-replay.log"
        report="$(grep -a actionfile "$replay_log" 2>/dev/null || true)"
        report_source="$replay_log"
    fi
    if [ -n "$report" ]; then
        printf '    %s\n' ${(f)report}
    else
        printf '    no report -- the app exited before replaying, or never saw the flag\n'
    fi

    # What those lines say about the desktop, rather than about this app.
    # `SendInput exited with status 5` there is Windows refusing our input
    # outright -- locked, or an elevated window in front -- and every capture
    # this run took is then evidence about nothing. ui-lock.zsh keeps the
    # observation, so the next acquire waits instead of repeating this run
    # blind. A detector nobody calls is worth as little as a mutex nobody
    # takes, which is why the call is here and not left to the reader.
    #
    # Its status is deliberately dropped: this script's exit code means "the run
    # happened", and a verdict on the desktop is a different claim. `check`
    # states its own on the lines it prints.
    #
    # 那些訊息對「桌面」而非對「這支 app」說了什麼。其中的 `SendInput exited with status 5` 代表
    # Windows 直接拒絕了我方輸入——鎖定中，或前方站著提權視窗——此時本次執行所取得的每一張截圖都
    # 不構成任何證據。ui-lock.zsh 會保留這項觀察，好讓下一次 acquire 選擇等待，而不是盲目重演這次
    # 執行。沒有人呼叫的偵測器，與沒有人取用的互斥鎖一樣不值錢，因此這個呼叫寫在這裡，而不是留給
    # 讀者自行處理。
    #
    # 刻意捨棄它的結束狀態：本腳本的 exit code 表示「這次執行發生了」，而對桌面的判決是另一回事。
    # `check` 會用它自己印出的訊息說明結論。
    # No "replayed" line, or a "failed" one, makes the run exit 6 at the end.
    # 沒有「replayed」那一行、或有「failed」那一行，該次執行最後會以 exit 6 結束。
    if [[ "$report" != *'-actionfile: replayed'* || "$report" == *'-actionfile: failed'* ]]; then
        replay_failures=$(( replay_failures + 1 ))
    fi

    zsh "$ui_lock_script" check "$report_source" || true
}

print_summary_wsl() {
    printf '\n==> WSLg %s diagnostics\n' "$app"
    # The app's log by absolute path, the extra log relative to output/ -- the cd
    # still serves the second one, which the library writes there.
    # app 的 log 以絕對路徑指定，extra log 則相對於 output/——那個 cd 仍為後者服務，因為它是由
    # 函式庫寫在該處的。
    MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- zsh -lc \
        "cd ~/proj/swift-cross-ui/testapp/output && grep -hE '$summary_pattern' $wsl_events_dir/$log_name $extra_log 2>/dev/null | sed 's/^$app [0-9-]* [0-9:]* +0000 //' | sort -u" || true
    # Read through WSL: the app ran from the rsync'd Linux copy, so its stderr
    # landed in the Linux output directory, not the Windows one.
    # 透過 WSL 讀取：app 是從 rsync 過去的 Linux 副本啟動的，其 stderr 落在 Linux 端的 output
    # 目錄，而非 Windows 端。
    if [ -n "$action_file" ]; then
        printf '==> Action file report\n'
        local report
        report="$(MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- zsh -lc \
            "grep -a actionfile ~/proj/swift-cross-ui/testapp/output/$actionfile_log 2>/dev/null" \
            || true)"
        if [ -n "$report" ]; then
            printf '%s\n' "$report" | sed 's/^/    /'
        else
            printf '    no report -- the app exited before replaying, or never saw the flag\n'
        fi
        # Same verdict as print_actionfile_report. / 判準與 print_actionfile_report 相同。
        if [[ "$report" != *'-actionfile: replayed'* || "$report" == *'-actionfile: failed'* ]]; then
            replay_failures=$(( replay_failures + 1 ))
        fi
    fi
}

wsl_renderer_preflight() {
    local egl_output egl_renderer expected matched=0
    egl_output="$(MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- \
        env ${(z)render_env} timeout 10 eglinfo -p wayland -B 2>&1 || true)"
    egl_renderer="$(printf '%s\n' "$egl_output" \
        | sed -n 's/^OpenGL core profile renderer: //p' | head -1)"

    printf '==> GtkBackend renderer mode: %s\n' "$render_mode"
    printf '    Wayland EGL: %s\n' "${egl_renderer:-unavailable}"
    case "$render_mode" in
        hw) expected='D3D12'; [[ "$egl_renderer" == D3D12\ * ]] && matched=1 ;;
        sw) expected='llvmpipe'; [[ "$egl_renderer" == llvmpipe\ * ]] && matched=1 ;;
        *) printf 'Unknown render mode: %s\n' "$render_mode" >&2; return 64 ;;
    esac
    if [ "$matched" -ne 1 ]; then
        printf 'Renderer preflight failed: -render %s expected %s, got %s\n' \
            "$render_mode" "$expected" "${egl_renderer:-nothing}" >&2
        return 1
    fi
}

print_renderer_wsl() {
    local stderr_file="$1"
    local report
    report="$(MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- \
        cat "/home/lowei/proj/swift-cross-ui/testapp/output/$stderr_file" 2>/dev/null \
        | tr -d '\r' \
        | grep -iE 'Not using|renderer is|Failed to realize' \
        | head -10 || true)"
    printf '\n==> GtkBackend GSK renderer diagnostics (%s)\n' "$render_mode"
    if [ -n "$report" ]; then
        printf '%s\n' "$report" | sed 's/^/    /'
    else
        printf '    no renderer rejection lines; EGL preflight above is authoritative\n'
    fi
}

# Runs a build, prints the lines matching $1, and ends the run when the build
# fails. The three build steps used to be `compile.zsh ... | grep PATTERN ||
# true`, and the `|| true` discarded compile.zsh's status along with grep's: a
# failed build was followed by launching whatever binary the last good build
# left, and test.zsh returned 0. Reported from Windows on 2026-10-07, twice in
# one evening on --wsl, where the run then tested the old GTK shaders. The
# full log is kept in a file so the failure can show its tail, since the
# filter would hide most of a compiler error.
# 執行建置、印出符合 $1 的行，建置失敗時結束本次執行。三個建置步驟原本是
# `compile.zsh ... | grep PATTERN || true`,而 `|| true` 連同 grep 的結束碼把 compile.zsh 的也丟掉了:
# 建置失敗之後照樣啟動上一次成功建置留下的執行檔，test.zsh 回傳 0。2026-10-07 由 Windows 回報，同一晚在
# --wsl 上發生兩次，那幾次測的是舊的 GTK shader。完整記錄寫進檔案，失敗時才能顯示尾段——過濾器會藏掉
# 編譯錯誤的大半。
run_build() {
    local pattern="$1"
    shift
    local build_log rc=0
    build_log="$(mktemp)"
    "$@" >"$build_log" 2>&1 || rc=$?
    grep -E "$pattern" "$build_log" || true
    if [ "$rc" -ne 0 ]; then
        printf '!! build of %s failed (exit %s); not launching an older binary. Last lines:\n' \
            "$app" "$rc" >&2
        tail -25 "$build_log" | sed 's/^/    /' >&2
        rm -f -- "${build_log:?}"
        exit 1
    fi
    rm -f -- "${build_log:?}"
}

# The GPU a Windows GtkBackend run draws on. GTK renders through OpenGL, and
# Windows picks an OpenGL process's adapter only from a per-executable policy in
# HKCU\Software\Microsoft\DirectX\UserGpuPreferences, read when the process
# starts (see GtkBackend+GraphicsAdapters.swift). With no value a laptop puts it
# on the power-saving iGPU. Measured 2026-10-19, P66 launched directly, three
# runs each, interleaved: AMD Radeon iGPU 12/13/16 animation samples, RTX 4060
# 20/19/21. So `-render hw` (the default, as under WSLg) writes
# GpuPreference=2 for this run's exe and puts back whatever was there after the
# app is closed; `TEST_GPU=default` leaves the policy alone. WinUI is not
# touched: it selects its adapter through DXGI (-GPU).
# Windows 上 GtkBackend 執行時所用的 GPU。GTK 經由 OpenGL 繪製，而 Windows 只依
# HKCU\Software\Microsoft\DirectX\UserGpuPreferences 中「每個執行檔」的政策、在行程啟動時選擇 OpenGL 介面卡
# (見 GtkBackend+GraphicsAdapters.swift)。沒有設定時，筆電會把它放在省電的內顯上。2026-10-19 實測，直接啟動
# P66、交錯各三次:AMD Radeon 內顯 12/13/16 個動畫樣本,RTX 4060 為 20/19/21。因此 `-render hw`(預設，與 WSLg
# 相同)會為本次執行的 exe 寫入 GpuPreference=2，並在 app 關閉後放回原本的值;`TEST_GPU=default` 則不動該政策。
# WinUI 不受影響：它經由 DXGI 選擇介面卡(-GPU)。
gpu_preference_key='HKCU\Software\Microsoft\DirectX\UserGpuPreferences'
gpu_preference_exe=''
gpu_preference_saved=''

gpu_preference_prefer_discrete() {
    local exe_path="$1"
    gpu_preference_exe=''
    case "$exe_path" in
        *-gtk4.exe) ;;
        *) return 0 ;;
    esac
    if [ "${TEST_GPU:-}" = "default" ] || [ "${TEST_RENDER_MODE:-hw}" != "hw" ]; then
        return 0
    fi
    local win_path
    win_path="$(cygpath -w "$exe_path")"
    # The current value, if any, to put back afterwards.
    # 目前的值(若有)，之後要放回去。
    gpu_preference_saved="$(MSYS2_ARG_CONV_EXCL='*' reg.exe query "$gpu_preference_key" \
        /v "$win_path" 2>/dev/null | awk '/REG_SZ/ { sub(/.*REG_SZ[ \t]+/, ""); print }' || true)"
    # `|| true`: no value yet makes reg.exe fail, and under `set -e` with
    # pipefail that stopped the whole run right after "==> Running".
    # `|| true`:尚無此值時 reg.exe 會失敗，在 `set -e` 加 pipefail 之下整個執行就停在 "==> Running" 之後。
    # A run stopped before its restore leaves our own value behind; that is
    # not a preference to put back. / 中途被停掉的執行會留下我們自己的值，那不是要放回去的偏好。
    if [ "$gpu_preference_saved" = "GpuPreference=2;" ]; then
        gpu_preference_saved=''
    fi
    if MSYS2_ARG_CONV_EXCL='*' reg.exe add "$gpu_preference_key" /v "$win_path" \
        /t REG_SZ /d 'GpuPreference=2;' /f >/dev/null 2>&1; then
        gpu_preference_exe="$win_path"
        printf '==> GPU: high performance for %s (was %s)\n' "${exe_path:t}" \
            "${gpu_preference_saved:-unset}"
    else
        printf '!! GPU: could not write the preference for %s; it runs on the default GPU\n' \
            "${exe_path:t}" >&2
    fi
}

gpu_preference_restore() {
    [ -n "$gpu_preference_exe" ] || return 0
    if [ -n "$gpu_preference_saved" ]; then
        MSYS2_ARG_CONV_EXCL='*' reg.exe add "$gpu_preference_key" /v "$gpu_preference_exe" \
            /t REG_SZ /d "$gpu_preference_saved" /f >/dev/null 2>&1
    else
        MSYS2_ARG_CONV_EXCL='*' reg.exe delete "$gpu_preference_key" /v "$gpu_preference_exe" \
            /f >/dev/null 2>&1
    fi
    gpu_preference_exe=''
}

# Closes a Narrator this run started. Left on, it draws a topmost highlight window over whatever has the focus, and
# every later app is driven underneath it: in CI run 51490190840 P69 started it, then stopped because P69-WinUI.exe was
# missing, and ten minutes later P79 failed with its button covered by class HighlightCursorClass. Narrator runs with
# uiAccess, so taskkill gets "Access is denied" from an ordinary shell (2026-10-08); a CI runner is an administrator, so
# it is tried and the result is read back. One that was already running is not ours to close.
# 關閉本次執行啟動的 Narrator。不關的話，它會在取得焦點的東西上畫一個 topmost 標示視窗，之後每支 app 都在它底下被驅動:
# CI run 51490190840 中,P69 啟動它之後因為缺少 P69-WinUI.exe 而結束，十分鐘後 P79 的按鈕被類別 HighlightCursorClass 蓋住而
# 失敗。Narrator 以 uiAccess 執行，一般 shell 的 taskkill 會得到「Access is denied」(2026-10-08);CI runner 是系統管理員，所以
# 試著關閉並讀回結果。原本就在執行的 Narrator 不由我們關閉。
narrator_started=0
narrator_running() {
    MSYS2_ARG_CONV_EXCL='*' tasklist.exe /NH /FI "IMAGENAME eq Narrator.exe" 2>/dev/null | grep -qi 'Narrator.exe'
}
stop_narrator() {
    if [ "$narrator_started" -eq 1 ] && narrator_running; then
        printf '==> Narrator: the action file did not turn it off; closing it\n'
        MSYS2_ARG_CONV_EXCL='*' taskkill.exe /F /IM Narrator.exe >/dev/null 2>&1 || true
        sleep 1
    fi
    narrator_started=0
    if narrator_running; then
        printf '==> WARNING: Narrator is still running, and covers the apps tested after this one.\n'
        printf '    Press Ctrl+Win+Enter to close it.\n'
    else
        printf '==> Narrator: off\n'
    fi
}

run_windows() {
    local out="$script_dir/output"
    local label="${app:l}-windows"

    # GTK's bin directory on PATH for the launch, not only for the build.
    #
    # compile.zsh exports it, but that only lasts for the build shell -- so an
    # app built with -gtk4 and launched from here died before main with
    # `api-ms-win-crt-locale-l1-1-0.dll: cannot open shared object file`. The
    # missing library is the UCRT rather than GTK, which sends the reader
    # looking for a broken Visual C++ install; what is actually missing is the
    # whole directory that would have satisfied both.
    #
    # This was invisible until an action file forced stderr to be kept. Every
    # earlier Windows run sent it to /dev/null, so a -gtk4 build that never
    # started looked exactly like one that started and rendered nothing.
    #
    # 讓 GTK 的 bin 目錄在「啟動」時也位於 PATH 上，而不只是在「建置」時。
    #
    # compile.zsh 有 export 它，但那只在建置的 shell 中有效——因此以 -gtk4 建置、再由此處啟動的
    # app，會在進入 main 之前就以
    # `api-ms-win-crt-locale-l1-1-0.dll: cannot open shared object file` 死掉。缺少的那個函式庫是
    # UCRT 而非 GTK，這會把讀者引向「Visual C++ 安裝損壞」的方向；但真正缺少的，是那個原本能同時
    # 滿足兩者的整個目錄。
    #
    # 在動作檔迫使 stderr 被保留之前，此問題完全不可見。先前每一次 Windows 執行都把 stderr 送進
    # /dev/null，因此「一個從未啟動的 -gtk4 建置」與「一個啟動了卻什麼都沒繪製的建置」看起來
    # 一模一樣。
    # Converted to POSIX form before it goes anywhere near PATH. `:` is the
    # separator here, so `C:/gtk4/bin` is not one entry -- it is `C` and
    # `/gtk4/bin`, neither of which exists, and the entry that was supposed to
    # fix the launch instead adds two broken ones. The first attempt at this fix
    # did exactly that and changed nothing.
    # 在放進 PATH 之前先轉為 POSIX 形式。此處的 `:` 是分隔符，因此 `C:/gtk4/bin` 並非單一項目——
    # 它是 `C` 與 `/gtk4/bin` 兩項，兩者都不存在；原本要修好啟動問題的那一項，反而新增了兩個壞掉的
    # 項目。本修正的第一次嘗試正是如此，且毫無作用。
    # Which runtime, and why there can be two, is answered in one place.
    # 「用哪一份 runtime、為什麼會有兩份」,在同一個地方回答。
    source "${support_dir}/gtk_runtime.zsh"
    local gtk_path
    gtk_path="$(scui_gtk_runtime_path)"
    if [ -d "${gtk_path%%:*}" ]; then
        export PATH="$gtk_path:$PATH"
    fi

    if [ "$do_build" -eq 1 ]; then
        printf '==> Building %s for Windows\n' "$app"
        # SCUI_DEBUG=1 whenever an action file is being replayed, because
        # without it the flag does not exist in the binary. A build that omits
        # it produces an executable that ignores -actionfile entirely -- which
        # is the whole point of DebugFeatures, and which this script then
        # reported as "the app never saw the flag". Correct, and useless.
        # 只要要重放動作檔就帶上 SCUI_DEBUG=1，因為少了它，該旗標根本不存在於執行檔中。省略它的
        # 建置會產生一個完全忽略 -actionfile 的執行檔——那正是 DebugFeatures 的目的，而本腳本當時
        # 把它回報為「app 從未看到該旗標」。正確，但毫無用處。
        # The backend being run is the one built. Without -gtk4 here a
        # TEST_BACKEND=gtk4 run built the WinUI exe and then launched the old
        # Pn-gtk4.exe: P101 on 2026-10-21 rebuilt P101-WinUI.exe with a
        # ScrollTransition fix while the GTK run measured a build from the day
        # before, and said nothing about it.
        # 執行哪個 backend,就建置哪個。這裡少了 -gtk4 時,TEST_BACKEND=gtk4 的執行會建置 WinUI 的 exe,
        # 然後啟動舊的 Pn-gtk4.exe:2026-10-21 的 P101 以 ScrollTransition 修正重建了 P101-WinUI.exe,
        # GTK 那一輪量的卻是前一天的建置，而且沒有任何訊息。
        local compile_backend=()
        [ "${TEST_BACKEND:-}" = "gtk4" ] && compile_backend=(-gtk4)
        run_build 'error:|Build of product' \
            env SCUI_DEBUG="${action_file:+1}" zsh "$script_dir/compile.zsh" "${compile_backend[@]}" "$app"
    fi

    mkdir -p "$out"
    # Created before the launch, not after. The app writes through `try?`, so a
    # missing directory produces no file, no error and no log line.
    # 在啟動之前建立，而非之後。app 以 `try?` 寫入，因此目錄不存在時不會有檔案、不會有錯誤，
    # 也不會有任何一行 log。
    mkdir -p "$events_dir"
    : > "$events_dir/$log_name"
    # `if`, not `[ -n ... ] && ...`: under `set -e` a false test as the last
    # command in the list aborts the script.
    # 用 `if` 而非 `[ -n ... ] && ...`：在 `set -e` 下，測試為假會使整個腳本中止。
    if [ -n "$extra_log" ]; then
        : > "$out/$extra_log"
    fi
    if [ -n "$action_file" ]; then
        : > "$out/actionfile-replay.log"
    fi
    local args="$app_args"
    if [ -n "$action_file" ]; then
        # cygpath -m, because the app is a Windows binary and cannot open an
        # MSYS path such as /c/Users/... . Nothing reports this: Foundation
        # returns nil, the backend logs that the file could not be read, and
        # the window sits there looking like the replay did nothing.
        # 使用 cygpath -m：該 app 是 Windows 原生執行檔，無法開啟 /c/Users/... 這類 MSYS 路徑。
        # 沒有任何機制會回報此事：Foundation 回傳 nil，backend 記錄檔案無法讀取，而視窗就這樣停在
        # 那裡，看起來就像重放什麼都沒做。
        args="$args -actionfile $(windows_path_mixed "$action_file")"
        printf '==> Action file: %s\n' "${action_file:t}"
        # Replays are measured at the default text size, whatever this machine's is (Settings > Accessibility > Text size).
        # 重放的座標以預設文字大小量測，不論這台機器的設定為何(設定 > 協助工具 > 文字大小)。
        export SCUI_TEXT_SIZE="${SCUI_TEXT_SIZE:-large}"
    fi

    clear_desktop_windows

    printf '==> Launching %s.exe\n' "$app"
    # stderr kept, not discarded, when a file is being replayed. The backend
    # reports there whether the replay ran, and a failed replay leaves a window
    # that looks untouched -- indistinguishable from the app ignoring the input,
    # and the wrong thing to go looking for. Measured: the first run through
    # this script dropped the line and the failure read as a product defect.
    # 重放動作檔時保留 stderr 而不丟棄。backend 在該處回報重放是否執行；失敗的重放會留下一個看似
    # 未被觸碰的視窗，與「app 忽略了輸入」無法區分，而那是錯誤的追查方向。實測：本腳本的第一次
    # 執行丟掉了這行訊息，於是該失敗看起來像是產品缺陷。
    # Which build to run, when the same app can exist for both backends.
    #
    # An ambiguity is refused rather than guessed. Picking one silently is the
    # failure this suffix exists to prevent: the wrong backend runs, its window
    # carries the same title, and every capture and every number afterwards
    # describes something nobody asked about. `TEST_BACKEND=gtk4` or
    # `TEST_BACKEND=WinUI` answers it; a per-app test_Pn.zsh can export it.
    #
    # The unsuffixed name is still accepted, alone, so a checkout built before
    # the suffix existed keeps working -- but it loses to a suffixed build,
    # because a stale unsuffixed file is exactly what would otherwise be run.
    #
    # 當同一個 app 兩個 backend 都可能存在時，要執行哪一個。
    #
    # 遇到歧義時拒絕，而不是猜。默默選一個正是這個後綴要防的失敗：錯的 backend 被執行，它的視窗
    # 帶著相同的標題，而其後的每一張截圖與每一個數字，描述的都是沒人問過的東西。
    # `TEST_BACKEND=gtk4` 或 `TEST_BACKEND=WinUI` 可以回答它；各 app 的 test_Pn.zsh 也能 export。
    #
    # 無後綴的名稱在「僅它存在」時仍被接受，使後綴出現之前建置的 checkout 仍可運作——但它會輸給
    # 有後綴的建置，因為一個過期的無後綴檔案，正是否則會被執行的那個東西。
    local candidates=()
    if [ -n "${TEST_BACKEND:-}" ]; then
        if [ -f "$out/$app-$TEST_BACKEND.exe" ]; then
            candidates=("$app-$TEST_BACKEND.exe")
        else
            printf '!! TEST_BACKEND=%s but %s/%s-%s.exe does not exist\n' \
                "$TEST_BACKEND" "$out" "$app" "$TEST_BACKEND" >&2
            exit 1
        fi
    else
        for suffix in -WinUI -gtk4; do
            [ -f "$out/$app$suffix.exe" ] && candidates+=("$app$suffix.exe")
        done
        if [ ${#candidates[@]} -eq 0 ] && [ -f "$out/$app.exe" ]; then
            candidates=("$app.exe")
        fi
    fi
    if [ ${#candidates[@]} -eq 0 ]; then
        printf '!! no build of %s in %s -- run compile.zsh first\n' "$app" "$out" >&2
        exit 1
    fi
    if [ ${#candidates[@]} -gt 1 ]; then
        printf '!! %s exists for more than one backend: %s\n' "$app" "${candidates[*]}" >&2
        printf '!! set TEST_BACKEND=WinUI or TEST_BACKEND=gtk4; refusing to guess\n' >&2
        exit 1
    fi
    win_exe="${candidates[1]}"
    printf '==> Running %s\n' "$win_exe"
    # A `-gtk4.actions` file is GtkBackend-only, as sweep_apple.zsh treats it:
    # its coordinates and probes are GTK's. Measured 2026-11-13: the P50 popover
    # diagnostics, run on WinUI, clicked a GTK-layout anchor, opened nothing, and
    # failed at the first `origin=popover` row.
    # `-gtk4.actions` 檔只給 GtkBackend(與 sweep_apple.zsh 相同):其中的座標與探針是 GTK 的。2026-11-13 實測:
    # P50 的 popover 診斷檔在 WinUI 上點到 GTK 版面的錨點，什麼都沒開，在第一個 `origin=popover` 列失敗。
    if [[ -n "${action_file:-}" && "${action_file:t}" == *-gtk4.actions && "$win_exe" != *-gtk4.exe ]]; then
        printf '!! %s is GtkBackend-only; run it with TEST_BACKEND=gtk4, not %s\n' "${action_file:t}" "$win_exe" >&2
        exit 1
    fi
    gpu_preference_prefer_discrete "$out/$win_exe"

    # An action file carrying the line `# narrator: on` is a screen-reader walk.
    # Narrator is started here, after the last refusal and before the app, so the app's window opens ON
    # TOP of Narrator Home rather than under it, and the file's last rows turn
    # it off again (Ctrl+Win+Enter) -- the user's rule, 2026-10-08: running only
    # while testing, closed when the app closes. Left running, it reads every
    # terminal redraw aloud ("space", "space", ...).
    # 帶有 `# narrator: on` 這一行的動作檔是螢幕閱讀器走訪。Narrator 在 app 之前於此啟動，讓 app 的視窗開在
    # Narrator Home 之上而非之下；動作檔的最後幾列再把它關掉(Ctrl+Win+Enter)——使用者 2026-10-08 的規則：
    # 只在測試時執行，app 關閉時就關。不關的話，它會把終端機的每次重畫都唸出來(「space」、「space」……)。
    # 放在最後一個拒絕之後：這裡以上的 `exit 1` 不會留下一個沒人關的 Narrator。
    local wants_narrator=0
    if [ -n "$action_file" ] && grep -q '^# narrator: on' "$action_file"; then
        wants_narrator=1
        if narrator_running; then
            printf '==> Narrator: already running; the action file turns it off at the end\n'
        else
            printf '==> Narrator: starting it for this action file\n'
            narrator_started=1
            MSYS2_ARG_CONV_EXCL='*' cmd.exe /c start "" Narrator.exe
            sleep 6
        fi
    fi

    # Mixed Windows form for SCUI_DEBUG_EVENTS_DIR, for the same reason
    # `-actionfile` gets `cygpath -m` a few lines above: this is a native
    # Windows binary and Foundation cannot open an MSYS path such as
    # /c/Users/... . It would fail through `try?` and leave no log at all.
    # SCUI_DEBUG_EVENTS_DIR 採 Windows 混合式路徑，理由與上方 `-actionfile` 使用 `cygpath -m`
    # 相同：這是原生 Windows 執行檔，Foundation 打不開 /c/Users/... 這類 MSYS 路徑，寫入會被
    # `try?` 吞掉，最後連一個 log 檔都不會有。
    local events_dir_win
    events_dir_win="$(windows_path_mixed "$events_dir")"

    # stdout and stderr both to the action-file log, with or without an action
    # file, as macOS does (2026-10-22). Before, stdout went to /dev/null in both
    # branches and stderr too when no file was given, so print() output -- P75's
    # "close handler" line -- was lost on Windows. See the WSL launch below.
    # stdout 與 stderr 都寫進動作檔 log,不論有沒有動作檔，與 macOS 相同(2026-10-22)。在那之前兩個分支都把 stdout
    # 丟到 /dev/null,沒有動作檔時連 stderr 也丟，所以 print() 的輸出——P75 的 close handler 那一行——在 Windows 上消失。
    # Preserve an early process exit even when no window or replay log exists.
    # 即使尚無視窗或重放輸出，仍記錄行程提早結束的退出碼。
    ( cd "$out" || exit 1
      win_result=0
      env SCUI_DEBUG_EVENTS_DIR="$events_dir_win" ${(z)app_env} \
          "./$win_exe" "${(@Q)${(z)args}}" >"$actionfile_log" 2>&1 || win_result=$?
      printf "launch: %s exited %d / 行程結束碼 %d\n" "$win_exe" "$win_result" "$win_result" >>"$actionfile_log"
      exit "$win_result" ) &

    capture -d 1 -w "$title" "$label-1s"
    if wait_for_marker_windows; then
        showtime "Windows $app"
        capture -d 1 "${final_window[@]}" "$label-final"
    else
        capture -d 0 -w "$title" "$label-timeout"
    fi

    if MSYS2_ARG_CONV_EXCL='*' taskkill.exe /F /IM "$win_exe" 2>&1 | grep -q SUCCESS; then
        printf '==> Closed %s\n' "$win_exe"
    else
        printf '==> WARNING: %s may still be running; check with tasklist\n' "$win_exe"
    fi
    gpu_preference_restore

    # The action file turns Narrator off with its last rows; stop_narrator closes one it left on.
    # 動作檔以最後幾列關閉 Narrator;它沒關掉的，由 stop_narrator 關閉。
    if [ "$wants_narrator" -eq 1 ]; then
        sleep 2
        stop_narrator
    fi

    print_summary_windows
    check_expectation
    check_process_exit
    check_pixel_expectations
    check_screen_windows
}

# Keeps one small WSLg window open for as long as WSL runs, and refuses to start
# a WSLg test when WSLg is already in copy mode.
#
# MEASURED 2026-10-14. About two and a half minutes after the last WSLg window
# closes, WSLg restarts itself -- weston and Windows' msrdc.exe both start
# again, the VM does not -- and every window after that restart is marked
# "[WARN:COPY MODE]" and captures black, xclock and a cairo-rendered GTK window
# as much as a GL one. Only `wsl --shutdown` brought it back; restarting
# msrdc.exe alone did not. With this window left open, 200 s of idling kept the
# same weston and msrdc and P76 captured normally; without it, the same 200 s
# ended in copy mode (rc=7).
#
# xclock comes from x11-apps, which install_tool_wsl.zsh already installs. It is
# left running on purpose; `winmin --clear` minimises it with everything else.
#
# 只要 WSL 在執行，就讓一個很小的 WSLg 視窗一直開著；WSLg 已經處於 copy mode 時，拒絕開始 WSLg 測試。
#
# 2026-10-14 實測。最後一個 WSLg 視窗關閉約兩分半後,WSLg 會自己重啟——weston 與 Windows 的 msrdc.exe
# 都重新啟動，虛擬機則沒有——之後的每個視窗都被標為「[WARN:COPY MODE]」且擷取為黑色,xclock 與 cairo
# 繪製的 GTK 視窗也一樣，不只 GL 視窗。只有 `wsl --shutdown` 能恢復；單獨重啟 msrdc.exe 沒有用。留著這個
# 視窗時，閒置 200 秒後 weston 與 msrdc 仍是同一份,P76 擷取正常；沒有它時，同樣的 200 秒以 copy mode 收場
# (rc=7)。
#
# xclock 來自 x11-apps,install_tool_wsl.zsh 本來就會安裝。刻意讓它一直執行;`winmin --clear` 會連同
# 其他視窗一起把它最小化。
wslg_keeper() {
    local winmin="$script_dir/helper/bin/winmin.exe" title="" tries=0 attempt
    [ -x "$winmin" ] || return 0
    # Two attempts. The first keeps a running xclock; the second replaces it.
    # Measured 2026-10-19: after the laptop slept and woke, the 2026-10-14
    # xclock was still running but had no window on the Windows side, so a
    # check that only asked "is xclock running?" kept it and then waited for a
    # title that never came. A keeper with no window keeps nothing alive.
    # 兩次嘗試。第一次保留正在執行的 xclock;第二次換掉它。2026-10-19 實測：筆電睡眠並喚醒後,2026-10-14 的
    # xclock 仍在執行，卻在 Windows 端沒有視窗，所以只問「xclock 在不在」的檢查保留了它，然後一直等一個不會
    # 出現的標題。沒有視窗的 keeper 什麼都撐不住。
    for attempt in keep replace; do
        if [ "$attempt" = replace ]; then
            MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- bash -lc \
                'pkill -x xclock; setsid xclock -geometry 80x80+0+0 >/dev/null 2>&1 & sleep 2' \
                >/dev/null 2>&1 || true
        else
            MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- bash -lc \
                'pgrep -x xclock >/dev/null || { setsid xclock -geometry 80x80+0+0 >/dev/null 2>&1 & sleep 2; }' \
                >/dev/null 2>&1 || true
        fi
        tries=0
        while [ "$tries" -lt 20 ]; do
            title="$("$winmin" --list 2>/dev/null | grep -a 'xclock (Ubuntu)' | head -1 || true)"
            [ -n "$title" ] && break 2
            sleep 0.5
            tries=$(( tries + 1 ))
        done
    done
    if [ -z "$title" ]; then
        printf '!! WSLg keeper window did not appear; copy mode cannot be checked before the run\n' >&2
        return 0
    fi
    if [[ "$title" == *'WARN:COPY MODE'* ]]; then
        printf '!! WSLg is in COPY MODE before the test started: every capture would be black.\n' >&2
        printf '!! Run `wsl --shutdown` (it stops everything in WSL), then run this test again.\n' >&2
        printf '!! WSLg 在測試開始前就處於 COPY MODE,每張擷取都會是黑的。請執行 `wsl --shutdown`\n' >&2
        printf '!! (會停止 WSL 內的一切)後重跑本測試。\n' >&2
        exit 7
    fi
    printf '==> WSLg keeper window: up, not in copy mode\n'
}

# Give the systemd user session the display variables, so xdg-desktop-portal-gtk can show a dialog.
#
# MEASURED 2026-10-20. Stock WSLg has no xdg-desktop-portal, but this distro gained one on
# 2026-09-17 (xdg-desktop-portal 1.21.1, -gtk 1.15.3). systemd starts it with no DISPLAY and no
# WAYLAND_DISPLAY, and GtkFileDialog prefers the portal whenever one answers: P62's save went to
# it, the journal read "Failed to open X11 display", no dialog reached the screen, and the
# Return meant for the dialog went to P62 instead -- the window stayed "Untitled" with no error
# anywhere in the test's own output. After `dbus-update-activation-environment --systemd DISPLAY
# WAYLAND_DISPLAY` and a restart of portal-gtk, the same action file saved Untitled.txt.
# The import does not survive a WSL restart, so it is repeated before every WSLg run; with the
# variables already present it does nothing. No `$` in the command: it crosses wsl.exe, which eats it.
#
# 讓 systemd 使用者工作階段取得顯示變數，好讓 xdg-desktop-portal-gtk 能顯示對話框。
#
# 2026-10-20 實測。原版 WSLg 沒有 xdg-desktop-portal,但這個發行版在 2026-09-17 裝上了一個
# (xdg-desktop-portal 1.21.1、-gtk 1.15.3)。systemd 啟動它時沒有 DISPLAY 也沒有 WAYLAND_DISPLAY,而只要
# portal 有回應,GtkFileDialog 就會交給它:P62 的存檔走到 portal,journal 寫著「Failed to open X11 display」,
# 沒有任何對話框出現在螢幕上，原本要給對話框的 Return 落到 P62 身上——視窗標題停在「Untitled」,而測試自己的
# 輸出裡沒有任何錯誤。執行 `dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY` 並重啟
# portal-gtk 之後，同一份 action 檔存下了 Untitled.txt。這個匯入在 WSL 重啟後不會保留，所以每次 WSLg 測試前
# 都重做一次；變數已在時它什麼都不做。指令裡沒有 `$`:它要穿過 wsl.exe,而 wsl.exe 會吃掉它。
wslg_portal_display() {
    local said
    said="$(MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- bash -lc \
        'systemctl --user show-environment 2>/dev/null | grep -q ^WAYLAND_DISPLAY= && exit 0; dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY >/dev/null 2>&1; systemctl --user try-restart xdg-desktop-portal-gtk.service >/dev/null 2>&1; printf imported' \
        2>/dev/null || true)"
    if [ "$said" = imported ]; then
        printf '==> WSLg portal: display variables given to the systemd user session; portal-gtk restarted\n'
    fi
}

run_wsl() {
    local label="${app:l}-wslg"

    wslg_keeper
    wslg_portal_display
    wsl_renderer_preflight

    if [ "$do_build" -eq 1 ]; then
        printf '==> Syncing sources to WSL\n'
        zsh "$script_dir/rsync_WSL.zsh" >/dev/null
        printf '==> Building %s for WSLg\n' "$app"
        # See the Windows branch: without SCUI_DEBUG=1 the -actionfile flag is
        # not compiled into the binary at all.
        # 見 Windows 分支：少了 SCUI_DEBUG=1，-actionfile 旗標根本不會被編入執行檔。
        run_build 'error:|Build of product' \
            env MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu --cd /home/lowei/proj/swift-cross-ui -- \
            zsh -lc "SCUI_DEBUG='${action_file:+1}' zsh testapp/compile.zsh $app"
    fi

    # The event log is created on the LINUX side, in the Linux copy of the repo.
    # `$wsl_events_dir` is expanded by this shell before the string is handed to
    # `wsl.exe`, so nothing with a `$` in it crosses the boundary -- the trap
    # documented in ~/.claude/CLAUDE.md, where `$var` is eaten even inside single
    # quotes. `MSYS2_ARG_CONV_EXCL='*'` keeps MSYS from rewriting the POSIX path
    # on the way out, as on every other wsl.exe call in this file.
    #
    # The renderer and extra logs stay in output/: they are shell redirections and
    # library output, not the app's own event log, so only one of the three moves.
    #
    # 事件 log 建立在 **Linux 側**、位於 repo 的 Linux 副本中。`$wsl_events_dir` 在字串交給
    # `wsl.exe` 之前就由本 shell 展開，因此沒有任何帶 `$` 的東西跨越邊界——那正是
    # ~/.claude/CLAUDE.md 所記載的陷阱：`$var` 即使包在單引號裡也會被吃掉。
    # `MSYS2_ARG_CONV_EXCL='*'` 則防止 MSYS 在送出時改寫該 POSIX 路徑，與本檔其他每一個
    # wsl.exe 呼叫一致。
    #
    # renderer log 與 extra log 仍留在 output/：它們是 shell 重導向與函式庫的輸出，而非 app 自身的
    # 事件 log，因此三者之中只有一個搬家。
    MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- zsh -lc \
        "mkdir -p $wsl_events_dir && : > $wsl_events_dir/$log_name && cd ~/proj/swift-cross-ui/testapp/output && : > $renderer_log$clear_extra_fragment"

    local args="$app_args"
    local renderer_stderr="$renderer_log"
    # stdout as well as stderr, as on macOS (2026-10-22). Until then stdout went to
    # /dev/null here and on Windows, so an app that reports with print() -- P75's
    # "close handler" line, which a831f45a was verified by on the Mac -- left no
    # trace on either, and its pass condition could not be read.
    # stdout 與 stderr 都保留，與 macOS 相同(2026-10-22)。在那之前，此處與 Windows 都把 stdout 丟到 /dev/null,
    # 用 print() 回報的 app——P75 的 close handler 那一行，a831f45a 在 Mac 上就是靠它驗證的——在兩邊都不留痕跡，
    # 它的通過條件也就無從讀取。
    local redirection=">$renderer_log 2>&1"
    if [ -n "$action_file" ]; then
        # Re-rooted onto the WSL copy of the repo. The file lives in the
        # Windows checkout, which WSL can reach as /mnt/c -- but the app is
        # launched from the rsync'd Linux copy, and giving it a /mnt/c path
        # would replay whichever version happened to be on the Windows side.
        # A path outside the repo is rejected rather than guessed at.
        # 重新指向 repo 的 WSL 副本。該檔案位於 Windows 端的 checkout，WSL 可透過 /mnt/c 存取
        # ——但 app 是由 rsync 過去的 Linux 副本啟動的，給它 /mnt/c 路徑等於重放「Windows 端當下
        # 恰好是哪個版本」。位於 repo 之外的路徑一律拒絕，而不做猜測。
        local relative="${action_file#$script_dir/}"
        if [ "$relative" = "$action_file" ]; then
            printf 'Action file must be inside %s: %s\n' "$script_dir" "$action_file" >&2
            exit 64
        fi
        args="$args -actionfile /home/lowei/proj/swift-cross-ui/testapp/$relative"
        # See the Windows branch: stderr carries the backend's report of whether
        # the replay ran, and discarding it makes a failed replay look like a
        # product defect.
        # 見 Windows 分支：stderr 承載 backend 對「重放是否執行」的回報，丟棄它會使失敗的重放
        # 看起來像產品缺陷。
        redirection=">$actionfile_log 2>&1"
        renderer_stderr="$actionfile_log"
        printf '==> Action file: %s\n' "${action_file:t}"
    fi

    # SCUI_DEBUG_EVENTS_DIR first, as a literal Linux path. `env` takes the
    # assignments in order and the app is the last word, so adding one here needs
    # nothing else; the value contains no space and no `$`, which is what makes it
    # safe to travel inside the `-lc` string.
    # SCUI_DEBUG_EVENTS_DIR 置於最前，是一條字面的 Linux 路徑。`env` 依序取用這些指派，而 app 是
    # 最後一個詞，因此在此加一項不需要其他改動；該值不含空白也不含 `$`，這正是它能安全穿越 `-lc`
    # 字串的原因。
    # X11, not Wayland. xdotool speaks XTEST, which is an X11 extension; a
    # GTK 4 app left to its own devices under WSLg becomes a Wayland client
    # with no X window at all, and Wayland deliberately does not let one
    # client drive another. Forced here rather than left to the tester,
    # because the failure is a replay that reports it could not find the
    # app's own window -- which reads as a bug in the finding, not as the
    # session being the wrong kind.
    # 強制使用 X11 而非 Wayland。xdotool 使用的 XTEST 是 X11 擴充；在 WSLg 下放任不管的 GTK 4
    # app 會成為 Wayland client，根本沒有 X window，而 Wayland 也刻意不允許一個 client 驅動
    # 另一個。在此強制而非交由測試者設定，是因為其失敗表現為「重放回報找不到 app 自己的視窗」
    # ——那看起來像是尋找邏輯的 bug，而不像是 session 型別不對。
    #
    # Every WSL launch, not only those with an action file (2026-10-22). Until
    # then a capture without one ran under Wayland and a replay under X11, so
    # the deck showed a window the UI tests never drove: a dark GTK title bar
    # with only a close button against WSLg's light frame with three. GTK_CSD=1
    # makes GTK draw its own dark header bar under X11 as well, the same bar
    # GTK draws on Windows. Action files keep their coordinates: GtkBackend
    # reports the bar's height and the replay adds it to `client` rows
    # (ActionFileReplay.clientContentOffset).
    # 每一次 WSL 啟動都這樣，不只帶動作檔的(2026-10-22)。在那之前，不帶動作檔的擷取跑在 Wayland、重放跑在 X11,
    # 簡報呈現的是 UI 測試從未驅動過的視窗：只有關閉鈕的深色 GTK 標題列，對上 WSLg 有三顆鈕的淺色框。GTK_CSD=1 讓
    # GTK 在 X11 下也畫自己的深色 header bar,與它在 Windows 上畫的相同。動作檔的座標不必改:GtkBackend 回報標題列
    # 的高度，重放把它加到 `client` 列上(ActionFileReplay.clientContentOffset)。
    local launch_env="SCUI_DEBUG_EVENTS_DIR=$wsl_events_dir GDK_BACKEND=x11 GTK_CSD=1 $render_env $app_env"

    clear_desktop_windows
    printf '==> Launching %s under WSLg\n' "$app"
    # Plain `$app_args`, deliberately unadorned. Unlike the Windows branch just
    # above -- which passes real argv words and so wants `(z)` -- this builds a
    # single command *string* for `zsh -lc`, and the inner shell does its own
    # parsing. Both parameter flags break that, in opposite directions:
    #
    #   (q)  escapes the spaces, so the inner shell sees one argument:
    #        P6 received `-f -autoplay --debug` whole and matched no flag.
    #   (z)  splits into separate words even inside double quotes, so `-lc`
    #        took `env ./P6 -f` as the command and quietly dropped the rest
    #        into its positional parameters. Measured: P6 logged
    #        `autoplay off` and never started playback.
    #
    # Every wrapper before P6 passed the single word `--debug`, where `(q)` is
    # a no-op -- which is why the original went unnoticed for so long, and why
    # the first attempt at a fix reproduced the same class of bug.
    # A value containing a space must be quoted inside TEST_APP_ARGS
    # (`-f "/path/with a space.webm"`); the quotes travel as literal text and
    # the inner shell honours them. Verified both ways.
    # 刻意使用未加任何旗標的 `$app_args`。與上方 Windows 分支不同——那裡傳遞的是真正
    # 的 argv 詞，因此需要 `(z)`——這裡組出的是給 `zsh -lc` 的單一命令「字串」，由內層
    # shell 自行解析。兩個參數旗標都會破壞它，且方向相反：
    #
    #   (q)  跳脫空白，內層 shell 只看到一個參數：P6 收到完整的
    #        `-f -autoplay --debug`，任何旗標都比對不到。
    #   (z)  即使在雙引號內仍會拆成多個詞，於是 `-lc` 把 `env ./P6 -f` 當成命令，
    #        其餘的靜靜落入位置參數。實測：P6 記錄 `autoplay off`，從未開始播放。
    #
    # P6 之前的每個 wrapper 都只傳單一詞 `--debug`，該情況下 `(q)` 等同無作用——這正是
    # 原本的問題長期未被發現的原因，也是第一次嘗試修正時又重現同類錯誤的原因。
    # 含空白的值必須在 TEST_APP_ARGS 內自行加引號（`-f "/path/with a space.webm"`）；
    # 引號會以字面文字傳遞，由內層 shell 解讀。兩種情況皆已驗證。
    MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu --cd /home/lowei/proj/swift-cross-ui/testapp/output -- \
        zsh -lc "env $launch_env ./$app $args $redirection" \
        >/dev/null 2>&1 &
    disown 2>/dev/null || true

    capture -d 1 -w "$title" "$label-1s"
    if wait_for_marker_wsl; then
        showtime "WSLg $app"
        capture -d 1 "${final_window[@]}" "$label-final"
    else
        capture -d 0 -w "$title" "$label-timeout"
    fi

    MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- zsh -lc "pkill -x '$app' 2>/dev/null" || true
    printf '==> Closed %s under WSLg\n' "$app"
    print_renderer_wsl "$renderer_stderr"
    print_summary_wsl
    check_screen_wsl
    check_pixel_expectations
}

# macOS uses AppKitSynthesiser, which posts directly into the app's own event
# queue and therefore does not need System Events Accessibility permission.
# macOS 使用 AppKitSynthesiser，直接把事件送入 app 自己的 event queue，因此不需要
# System Events 的輔助使用權限。
run_macos() {
    local out="$script_dir/output"
    local label="${app:l}-macos"
    # TEST_BACKEND=gtk4 runs the GtkBackend build (compile.zsh -gtk4, output/<app>-gtk4)
    # in the same bundle, so action files, captures and the replay wait are shared
    # with AppKit; the captures say gtk4 in their name.
    # TEST_BACKEND=gtk4 在同一個 bundle 中執行 GtkBackend 建置(compile.zsh -gtk4、
    # output/<app>-gtk4),動作檔、擷圖與重放等待與 AppKit 共用；擷圖檔名帶 gtk4。
    local mac_exe="$app"
    local mac_build_flags=()
    if [ "${TEST_BACKEND:-}" = "gtk4" ]; then
        mac_exe="$app-gtk4"
        mac_build_flags=(-gtk4)
        label="$label-gtk4"
    fi

    if [ "$do_build" -eq 1 ]; then
        printf '==> Building %s for macOS (%s)\n' "$app" "${TEST_BACKEND:-appkit}"
        run_build 'error:|Build complete|Build of product' \
            env SCUI_DEBUG="${action_file:+1}" zsh "$script_dir/compile.zsh" "${mac_build_flags[@]}" "$app"
    fi

    mkdir -p "$out"
    # Same as the Windows branch: the directory has to exist before the launch,
    # because the app's write goes through `try?` and reports nothing.
    # 與 Windows 分支相同：該目錄必須在啟動前就存在，因為 app 的寫入經由 `try?`，什麼都不會回報。
    mkdir -p "$events_dir"
    : > "$events_dir/$log_name"
    local action_log="$out/$actionfile_log"
    : > "$action_log"
    local args=( "${(@Q)${(z)app_args}}" )
    if [ -n "$action_file" ]; then
        action_file="${action_file:A}"
        args+=( -actionfile "$action_file" )
        printf '==> Action file: %s\n' "${action_file:t}"
        # Replays are measured at the default text size, whatever this Mac's is (System Settings > Accessibility).
        # 重放的座標以預設文字大小量測，不論這台 Mac 的設定為何(系統設定 > 輔助使用)。
        export SCUI_TEXT_SIZE="${SCUI_TEXT_SIZE:-large}"
    fi

    # Launched from a .app, not as a bare executable.
    #
    # SwiftPM produces a Mach-O with no Info.plist, so a bare launch has no
    # bundle identifier -- measured: lsappinfo reports bundleID=[ NULL ]. Anything
    # keyed on that identity behaves differently or not at all: NSWindow frame
    # autosave (upstream #383), AppStorage and any UserDefaults suite, and the
    # app's Dock and menu-bar identity. Copying the tracked template around the
    # built executable gives it one -- measured on the same binary:
    # bundleID="dev.swiftcrossui.testapp.debugTarget".
    #
    # The identity belongs to the bundle, so the process is called debugTarget
    # whichever Pn it is. That is why the pid is kept and why kill_existing
    # sweeps both names; killing by "$app" would miss it entirely.
    #
    # 以 .app 啟動，而非裸執行檔。
    #
    # SwiftPM 產出的是沒有 Info.plist 的 Mach-O，因此裸啟動不具 bundle identifier——實測：
    # lsappinfo 回報 bundleID=[ NULL ]。任何以該身分為鍵的東西행為都會不同或根本失效：NSWindow
    # 的 frame autosave（upstream #383）、AppStorage 與任何 UserDefaults suite，以及該 app 在
    # Dock 與選單列上的身分。把已納入版本控制的 template 套在建置好的執行檔外層即可賦予它身分——
    # 同一個 binary 實測：bundleID="dev.swiftcrossui.testapp.debugTarget"。
    #
    # 該身分屬於 bundle，因此無論是哪一支 Pn，行程名都是 debugTarget。這正是要保留 pid、且
    # kill_existing 必須兩個名稱都掃的理由；只用 "$app" 去 kill 會完全落空。
    if [ ! -d "$mac_template_dir" ]; then
        printf 'Missing macOS app template: %s\n' "$mac_template_dir" >&2
        return 1
    fi
    # One bundle identifier per Pn, stamped in rather than shipped in the
    # template.
    #
    # The template's identifier is a constant, so every test app used to run as
    # `dev.swiftcrossui.testapp.debugTarget` and share one UserDefaults domain.
    # NSWindow frame autosave lives there, and AppKitBackend keys it on the root
    # view's type -- measured in that domain on 2026-09-01:
    #
    #     "NSWindow Frame TupleView1<HotReloadableView>-0" = "620 65 1076 907 ..."
    #
    # That name is shared by every app whose root view is a plain
    # `TupleView1<HotReloadableView>`, which is most of them, so a window's size
    # was decided by whichever Pn had been resized last. P28 opened at 680x448
    # launched bare and at 1076x907 launched here, same binary, same commit --
    # which is why an action file measured one way missed by hundreds of points
    # replayed the other way.
    #
    # It also means AppStorage was shared: `p0LaunchCount` sat in the same
    # domain, so P0 counted launches of every other app as its own.
    #
    # 每一支 Pn 各有一個 bundle identifier，於此處寫入，而非由 template 帶著。
    #
    # template 的 identifier 是常數，因此每一支測試 app 都以
    # `dev.swiftcrossui.testapp.debugTarget` 執行，共用同一個 UserDefaults domain。NSWindow 的
    # frame autosave 就住在那裡，而 AppKitBackend 以 root view 的型別為其命名——2026-09-01 於該
    # domain 中實測，即為上方那一行。
    #
    # 那個名稱被「root view 為單純 `TupleView1<HotReloadableView>`」的每一支 app 共用，而那是其中
    # 大多數；於是一個視窗的尺寸，是由「最後被調整過大小的那一支 Pn」決定的。P28 以裸執行檔啟動時
    # 是 680x448，在此處啟動時是 1076x907——同一個 binary、同一個 commit——這正是「以其中一種方式
    # 量出的動作檔，用另一種方式重放時會差上數百點」的原因。
    #
    # 這也意味著 AppStorage 是共用的：`p0LaunchCount` 位於同一個 domain，因此 P0 把其他每一支 app
    # 的啟動都算成了自己的。
    rm -rf "$mac_bundle_dir"
    mkdir -p "${mac_bundle_executable:h}"
    cp "$mac_template_dir/Info.plist" "$mac_bundle_dir/Contents/Info.plist"
    cp "$mac_template_dir/PkgInfo" "$mac_bundle_dir/Contents/PkgInfo"
    # Lowercased, because a bundle identifier is matched case-insensitively by
    # Launch Services but stored as written, and two spellings of one app would
    # be two domains.
    # 轉為小寫，因為 Launch Services 比對 bundle identifier 時不分大小寫，但儲存時照原樣保留；
    # 同一支 app 的兩種寫法會變成兩個 domain。
    local bundle_id="dev.swiftcrossui.testapp.${app:l}"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $bundle_id" \
        "$mac_bundle_dir/Contents/Info.plist" >/dev/null
    printf '    bundle identifier: %s\n' "$bundle_id"
    # **Saved window frames are dropped before every launch**, so a window opens at
    # its scene's defaultSize on AppKit as it does on GTK, Windows and WSL, none of
    # which keep one. AppKitBackend restores `NSWindow Frame <id>` over defaultSize,
    # as SwiftUI does, which is right for an app and wrong for a test: on
    # 2026-10-22 P41 opened at 1202x799 on AppKit against 1340x888 on GTK, P17 at
    # 900x846 against 900x860, and P92 still held the 460-point frame from before
    # its defaultSize went to 640 -- each the size of some earlier run. Only those
    # keys go; AppStorage in the same domain stays (window_sizes_mac.zsh deletes the
    # whole domain because it measures nothing else). SCUI_KEEP_WINDOW_FRAME=1 keeps
    # them, to test restoration itself. The keys are read through a full read and
    # sed, not `| head` or `grep -q`, which pipefail would fail (test_ios.zsh, the
    # same day).
    # **每次啟動前丟掉儲存的視窗框**,讓 AppKit 上的視窗與 GTK、Windows、WSL 一樣以 scene 的 defaultSize 開啟——
    # 那三者都不保存視窗框。AppKitBackend 會用 `NSWindow Frame <id>` 蓋過 defaultSize(與 SwiftUI 相同),
    # 對 app 而言正確，對測試而言是錯的:2026-10-22 P41 在 AppKit 上開成 1202x799、GTK 上 1340x888,P17 是
    # 900x846 對 900x860,而 P92 仍留著 defaultSize 改成 640 之前那個 460 點寬的視窗框——每一個都是之前某次執行的
    # 尺寸。只刪這些鍵，同一 domain 裡的 AppStorage 保留(window_sizes_mac.zsh 刪整個 domain,因為它只量尺寸)。
    # SCUI_KEEP_WINDOW_FRAME=1 會保留它們，用來測試還原本身。鍵以完整讀取加 sed 取得，不用 `| head` 或
    # `grep -q`——pipefail 會讓那種寫法失敗(同日的 test_ios.zsh)。
    if [ "${SCUI_KEEP_WINDOW_FRAME:-0}" != 1 ]; then
        local saved_frames frame_key
        saved_frames="$(defaults read "$bundle_id" 2>/dev/null | sed -n 's/^ *"\(NSWindow Frame [^"]*\)" = .*/\1/p' || true)"
        for frame_key in ${(f)saved_frames}; do
            defaults delete "$bundle_id" "$frame_key" >/dev/null 2>&1 || true
            printf '    dropped saved frame: %s\n' "$frame_key"
        done
    fi
    rm -f "$mac_bundle_executable"
    cp "$out/$mac_exe" "$mac_bundle_executable"
    chmod +x "$mac_bundle_executable"
    # **The bundle is laid out as macOS expects (Contents/MacOS) and sealed with an ad-hoc
    # signature**, because UNUserNotificationCenter refuses anything less. Measured 2026-12-19 with
    # P137 on macOS 27, same binary, provisional authorization requested:
    #     flat bundle (exe beside Info.plist), linker signature only  -> UNErrorDomain Code=1 "(null)"
    #     flat bundle, `codesign -s -` on the bundle                   -> Code=1 "Notifications are not allowed for this application"
    #     Contents/MacOS, linker signature only                         -> Code=1 "(null)"
    #     Contents/MacOS, `codesign -s -`, on a normal volume           -> provisional, delivered
    #     the same under /private/tmp                                   -> Code=1
    # Launched by exec or by `open`, registered with lsregister or not: no difference. The seal
    # costs a second and changes nothing else an app sees.
    # **bundle 依 macOS 預期的結構(Contents/MacOS)擺放並以 ad-hoc 簽章封存**,因為 UNUserNotificationCenter 不接受更少的。
    # 2026-12-19 以 P137 在 macOS 27 上實測(同一個 binary,要求 provisional 授權):扁平 bundle 只有 linker 簽章 -> Code=1;
    # 扁平 bundle 加 `codesign -s -` -> Code=1「Notifications are not allowed」;Contents/MacOS 只有 linker 簽章 -> Code=1;
    # Contents/MacOS 加 `codesign -s -`、放在一般磁碟區 -> provisional、送達；同樣放在 /private/tmp -> Code=1。以 exec 或
    # `open` 啟動、有沒有 lsregister 都一樣。封存約花一秒，對 app 看得到的其他東西沒有影響。
    codesign --force --sign - "$mac_bundle_dir" >/dev/null 2>&1 \
        || printf '    !! ad-hoc signing of %s failed; notifications will be refused\n' "$mac_bundle_dir" >&2

    printf '==> Launching %s on macOS from .macApp/debugTarget.app\n' "$app"
    # A plain POSIX path here: this is a native macOS binary and there is no MSYS
    # layer to convert anything.
    # 此處直接使用 POSIX 路徑：這是原生 macOS 執行檔，沒有任何 MSYS 層需要轉換。
    # "${args[@]}", not ${(q)args}: (q) quotes each word for a shell that never reads it, so
    # P139's --title "Dr Lin" arrived as [Dr\ Lin] and "" as [''] (CI run 50429758211).
    # 用 "${args[@]}" 而非 ${(q)args}:(q) 是替一個不會再解析的 shell 加引號，P139 的 --title "Dr Lin" 因此收到 [Dr\ Lin](CI run 50429758211)。
    ( cd "$out" && env SCUI_DEBUG_EVENTS_DIR="$events_dir" ${(z)app_env} \
        "$mac_bundle_executable" "${args[@]}" >"$action_log" 2>&1 & )

    # macOS took no screenshots at all until now -- not failed ones, none. The
    # run announced "final screenshot follows" and then did not follow, because
    # screenshot.zsh had no macOS path to call. It has one now.
    # macOS 在此之前完全不曾截圖——不是失敗，而是根本沒有嘗試。執行過程會宣告
    # 「final screenshot follows」，然後並未跟上，因為 screenshot.zsh 當時沒有 macOS 路徑可供
    # 呼叫。現在它有了。
    capture -d 1 -w "$title" "$label-1s"
    if wait_for_marker_macos; then
        # **Wait for the replay to END before the showtime starts.** Until
        # 2026-09-27 the showtime ran from the render marker, so a replay longer
        # than the showtime was cut off by the window closing and the "final"
        # capture showed it half done. Found by sweep_apple.zsh: with a 2-second
        # showtime, two of P72's three files logged `replaying` and never
        # `replayed`; at the default 30 seconds the same happens to any file
        # longer than that. iOS does not need this -- its XCUITest runner
        # returns only when the replay has finished.
        #
        # **先等重放**結束**,再開始 showtime。**2026-09-27 之前,showtime 從算繪 marker 起算,
        # 因此一段比 showtime 長的重放會被「視窗關閉」截斷,而「final」擷圖拍到的是做到一半的畫面。
        # 由 sweep_apple.zsh 發現:showtime 設為 2 秒時,P72 三份檔案中有兩份記下了 `replaying`、
        # 卻從未記下 `replayed`;在預設的 30 秒下,任何比那更長的檔案也會如此。iOS 不需要這個——
        # 它的 XCUITest runner 只在重放結束之後才回傳。
        if [ -n "$action_file" ]; then
            local replay_waited=0
            printf '==> Waiting for the replay to finish'
            while [ "$replay_waited" -lt 600 ]; do
                if grep -aqE -- '-actionfile: (replayed|failed)' "$action_log" 2>/dev/null; then
                    break
                fi
                # **Stop when the app is gone.** A GTK app quits when its last window
                # closes, so a file that closes it (P75-close-the-window on GtkBackend)
                # ended the process, and this loop waited the full 600 s for a line
                # nobody was left to print (2026-10-22). The replay now reports at a
                # normal exit itself (ActionFileReplay.reportIfCutShort); a crash does
                # not, and this check keeps that from costing ten minutes too. The
                # same two names kill_existing uses.
                # **app 不在了就停止等待。**GTK app 在最後一個視窗關閉時結束，所以一份會關掉它的檔案
                # (GtkBackend 上的 P75-close-the-window)結束了行程，而這個迴圈為一行已經沒有人會印的字
                # 等滿 600 秒(2026-10-22)。重放現在會在正常結束時自行回報(ActionFileReplay.reportIfCutShort);
                # 崩潰則不會，這個檢查讓那種情況也不必耗上十分鐘。名稱與 kill_existing 用的兩個相同。
                if ! pgrep -x debugTarget >/dev/null 2>&1 && ! pgrep -x "$app" >/dev/null 2>&1; then
                    grep -aqE -- '-actionfile: (replayed|failed)' "$action_log" 2>/dev/null \
                        || printf ' the app exited without a replayed or failed line;'
                    break
                fi
                sleep 1
                replay_waited=$((replay_waited + 1))
                printf '.'
            done
            printf ' %ss\n' "$replay_waited"
        fi
        showtime "macOS $app"
        capture -d 1 "${final_window[@]}" "$label-final"
    else
        capture -d 0 -w "$title" "$label-timeout"
    fi

    pkill -TERM -x debugTarget 2>/dev/null || true
    pkill -TERM -x "$app" 2>/dev/null || true
    printf '==> Closed %s on macOS\n' "$app"
    print_summary_macos
    check_expectation  # macOS too since 2026-11-14: it ignored the line, as Windows did / macOS 自 2026-11-14 也檢查:過去和 Windows 一樣忽略這一行
    check_pixel_expectations
    check_screen_macos
}

wait_for_marker_macos() {
    local waited=0

    if [ -z "$marker" ]; then
        printf '==> No render marker configured; using launch timing\n'
        sleep 1
        return 0
    fi

    printf '==> Waiting for "%s"' "$marker"
    while [ "$waited" -lt "$timeout_seconds" ]; do
        # The app's stdout as well as its event log: P116 prints its marker, and
        # until 2026-11-13 every P116 run on macOS waited out the timeout for it.
        # Both files are emptied at launch, so neither holds an earlier run.
        # 除了事件 log 也看 app 的 stdout:P116 是印出它的標記，2026-11-13 之前 macOS 上每次執行都等到逾時。
        # 兩個檔在啟動時都會清空，不會含有上一次的內容。
        if grep -qs -- "$marker" "$events_dir/$log_name" "$script_dir/output/$actionfile_log"; then
            printf ' -- rendered after %ss\n' "$waited"
            return 0
        fi
        sleep 1
        waited=$((waited + 1))
        printf '.'
    done

    printf '\n==> Timed out after %ss\n' "$timeout_seconds"
    return 1
}

print_summary_macos() {
    local out="$script_dir/output"
    printf '\n==> macOS %s diagnostics\n' "$app"
    grep -hE "$summary_pattern" "$events_dir/$log_name" "$out/$actionfile_log" 2>/dev/null \
        | sed "s/^$app [0-9-]* [0-9:]* +0000 //" | sort -u || true
    # The app's update timings, when SCUI_UPDATE_STATS=1 asked for them (see
    # print_summary_windows).
    # SCUI_UPDATE_STATS=1 要求時，取 app 的更新耗時(見 print_summary_windows)。
    if [ "${SCUI_UPDATE_STATS:-0}" = 1 ]; then
        local update_stats
        update_stats="$(grep -ao "update-stats: [^[:cntrl:]]*" "$out/$actionfile_log" 2>/dev/null | tail -1 || true)"
        printf '==> %s\n' "${update_stats:-update-stats: none reported}"
    else
        # Said, not left out (see print_summary_windows). / 明講(見 print_summary_windows)。
        printf '==> %s\n' "update-stats: off (set SCUI_UPDATE_STATS=1)"
    fi
}

# Ctrl-C closes the app rather than orphaning it.
#
# The app is launched detached -- a subshell on Windows, `disown` under WSLg --
# so it outlives this script's own process group. Without this trap, Ctrl-C
# during the showtime wait killed the runner and left the window open, and the
# next run's `kill_existing` was the only thing that ever closed it. `kill_existing`
# already knows how to close it on both platforms, so the trap reuses it and
# exits with the conventional 130.
#
# Ctrl-C 會關閉該 app，而非使其成為孤兒行程。
#
# 該 app 以分離方式啟動——Windows 上是子 shell，WSLg 下是 `disown`——因此它的生命週期超出本腳本
# 自身的行程群組。若無此 trap，在 showtime 等待期間按下 Ctrl-C 會結束執行器卻留下視窗開著，而唯一
# 會關掉它的，是下一次執行的 `kill_existing`。`kill_existing` 本就知道如何在兩個平台上關閉它，因此
# 此 trap 直接沿用，並以慣例的 130 結束。
# One UI test at a time, taken here rather than left to whoever is running one.
#
# A mutex nobody calls is not a mutex. ui-lock.zsh was added so two tests could
# not screenshot each other, and then every test runner went on launching apps
# without asking for it -- so it only worked when a person or an agent
# remembered, which is the failure mode it exists to remove. Acquiring it here
# means every path through test.zsh is serialised, including the ones nobody
# thought about.
#
# It also waits while the desktop is known to be refusing synthesised input --
# locked, or with an elevated window in front -- because such a desktop makes
# input reach nothing while a window capture goes on returning the app drawn
# correctly, with no error anywhere. "Known" is the whole difficulty: the answer
# comes from a run that already tried, which is what the `check` call in
# print_actionfile_report records.
#
# SCUI_NO_UI_LOCK=1 skips it. A developer running one test on their own machine
# should not be blocked for up to 60 seconds by a lock left over from something
# they are not running, and a gate with no way past it gets deleted rather than
# fixed.
#
# 一次只跑一個 UI 測試，且由此處取得，而非交給執行測試的人自行處理。
#
# 沒有人呼叫的互斥鎖不是互斥鎖。當初加入 ui-lock.zsh 是為了讓兩個測試不會互相截圖，然而每一支
# 測試 runner 依舊照常啟動 app 而不去索取它——於是它只在人或 agent 記得時才生效，而那正是它要
# 消除的失敗模式。在此取得，代表經過 test.zsh 的每一條路徑都被序列化，包含沒人想到的那些。
#
# 它同時會在「已知桌面正在拒絕合成輸入」時等待——鎖定中，或前方站著提權視窗——因為這樣的桌面會讓
# 輸入什麼也碰不到，而視窗擷取仍持續回傳畫得正確的 app，且任何地方都不會報錯。困難之處全在「已知」
# 二字：答案來自一次已經嘗試過的執行，也就是 print_actionfile_report 中那個 `check` 呼叫所記錄的東西。
#
# SCUI_NO_UI_LOCK=1 可略過。開發者在自己機器上跑單一測試，不該被一個與他無關的殘留鎖擋上 60 秒；
# 而一個沒有繞道的閘門，最終會被刪掉而不是被修好。
ui_lock_script="$script_dir/ui-lock.zsh"
ui_lock_holder="test-${app:l}"
ui_lock_held=0

release_ui_lock() {
    [ "$ui_lock_held" -eq 1 ] || return 0
    # Not from a `$(...)` subshell: it inherits ui_lock_held=1 and would free the
    # parent's lock while the parent runs on. 不可由 `$(...)` 子 shell 釋放:它繼承了
    # ui_lock_held=1,會在父行程仍在執行時放掉父行程的鎖。
    (( ZSH_SUBSHELL == 0 )) || return 0
    ui_lock_held=0
    zsh "$ui_lock_script" release "$ui_lock_holder" >/dev/null 2>&1 || true
}

on_interrupt() {
    printf '\n==> Interrupted; closing %s\n' "$app"
    kill_existing
    [ "$narrator_started" -eq 0 ] || stop_narrator
    release_ui_lock
    exit 130
}
# TERM too, since 2026-09-30: an untrapped TERM kills zsh without running the
# EXIT trap, so a harness killed from outside left testapp/.ui-lock held by
# test-<app> and blocked every later run until someone released it by hand
# (it happened with test-p10 and test-p21). on_interrupt ends in `exit`, so the
# script does not resume after the handler -- the trap bug SoftPCB-UI found in
# its own `trap cleanup EXIT INT TERM`, which released the lock and then took six
# more captures.
# 自 2026-09-30 起也攔 TERM：未攔截的 TERM 會讓 zsh 直接結束而不執行 EXIT trap，因此從外部被 kill
# 的 harness 會讓 testapp/.ui-lock 留在 test-<app> 手上，擋住之後每一次執行，直到有人手動釋放
# （test-p10 與 test-p21 都發生過）。on_interrupt 以 `exit` 結束，所以處理完後腳本不會繼續往下跑
# ——那正是 SoftPCB-UI 在自己的 `trap cleanup EXIT INT TERM` 中發現的 trap 缺陷：它釋放了鎖，然後又
# 多拍了六張。
trap on_interrupt INT TERM

# Not for the delegated targets: `exec` replaces this process, so neither the
# release below nor an EXIT trap would ever run, and the lock would be held by
# nobody until it went stale.
# 不套用於委派的 target：`exec` 會取代本行程，因此下方的釋放與 EXIT trap 都不會執行，該鎖將由
# 「沒有人」持有，直到它過期為止。
case "$target" in
    ios|android) ;;
    *)
        if [ "${SCUI_NO_UI_LOCK:-0}" != "1" ]; then
            zsh "$ui_lock_script" acquire "$ui_lock_holder"
            ui_lock_held=1
            trap release_ui_lock EXIT
            # ZERR as well, because the EXIT trap alone does not run when
            # errexit fires inside a function -- and run_macos, run_wsl and
            # run_windows are functions. Measured with zsh 5.9: `set -e`, an EXIT
            # trap, and `f() { false; }; f` exit 1 without running the trap; a
            # top-level `false` runs it. So any failing step in run_macos before
            # "Launching" (2026-10-07: a log path that could not be truncated)
            # ended the run with the lock still held, and every later app in
            # sweep_drive_macos.zsh waited 900 s for it and was recorded
            # "never launched". ZERR fires before errexit exits, in a function
            # too. It also fires under `noerrexit` (capture() turns errexit off),
            # where the script carries on, hence the `-o errexit` test.
            # 也攔 ZERR,因為 errexit 若發生在函式內，單靠 EXIT trap 不會執行——而 run_macos、run_wsl、
            # run_windows 都是函式。zsh 5.9 實測:`set -e`、一個 EXIT trap、`f() { false; }; f` 以 1 結束而
            # 不執行 trap;頂層的 `false` 則會執行。所以 run_macos 在「Launching」之前任何一步失敗(2026-10-07:
            # 一個無法清空的 log 路徑)都會帶著鎖結束，而 sweep_drive_macos.zsh 之後的每一支 app 都等它 900 秒、
            # 被記成「never launched」。ZERR 在 errexit 結束前觸發，函式內亦然。它在 `noerrexit` 下也會觸發
            # (capture() 關掉了 errexit),那時腳本會繼續，所以要檢查 `-o errexit`。
            trap '[[ -o errexit ]] && release_ui_lock' ZERR
        fi
        ;;
esac

kill_existing

# iOS and Android delegate rather than reimplement. Their scripts already take a
# Pn as their first argument, so the only thing missing was a way to reach them
# through the same command and the same flag as every other platform.
#
# `exec` so the delegate's exit status is this script's, and so the trap above
# does not outlive it -- the delegate owns the app it launches and does its own
# cleanup.
#
# iOS 與 Android 採「轉呼叫」而非重新實作。那兩支腳本本來就以 Pn 作為第一個引數，因此唯一缺少的，
# 只是一條「用與其他平台相同的命令與相同的旗標」抵達它們的途徑。
#
# 使用 `exec`，讓委派對象的結束狀態即為本腳本的結束狀態，且上方的 trap 不會存活超過它——啟動的
# app 由委派對象自己擁有，也由它自己清理。
# The flags this run resolved to, in the delegate's spelling.
#
# `"$@"` was passed here before, and by this point the parse loop above has
# shifted every argument away -- so the delegate received the app name and
# nothing else. `test.zsh P14 --ios -n --showtime 5` reached test_ios.zsh as
# `test_ios.zsh P14`: the build was performed anyway and showtime fell back to
# 30. Traced with `zsh -x`; the exec line read `zsh …/test_ios.zsh P14`.
#
# Rebuilding the flags from the parsed state rather than forwarding raw
# arguments also means the two vocabularies cannot drift: whatever spelling the
# caller used, the delegate is handed the one it documents.
#
# 本次執行所解析出的旗標，以委派對象的寫法表達。
#
# 此處原本傳的是 `"$@"`，而到達這裡時，上方的解析迴圈已把每一個引數 shift 掉——因此委派對象收到
# 的只有 app 名稱，其餘什麼都沒有。`test.zsh P14 --ios -n --showtime 5` 抵達 test_ios.zsh 時是
# `test_ios.zsh P14`：建置照樣執行，showtime 也退回 30。以 `zsh -x` 追蹤確認，exec 那一行是
# `zsh …/test_ios.zsh P14`。
#
# 由解析後的狀態重建旗標、而非轉送原始引數，也使兩套詞彙不會分歧：無論呼叫端用哪種寫法，交到委派
# 對象手上的都是它自己文件所載的那一種。
delegated_args() {
    local -a args
    [ "$do_build" -eq 0 ] && args+=(--no-build)
    if [ "$showtime_seconds" -eq 0 ]; then
        args+=(--no-showtime)
    else
        args+=(--showtime "$showtime_seconds")
    fi
    [ -n "$action_file" ] && args+=(--actionfile "${action_file:A}")
    [ -n "$device_name" ] && args+=(--device "$device_name")
    printf '%s\n' "${args[@]}"
}

run_ios() {
    local -a args
    args=("${(@f)$(delegated_args)}")
    # App arguments, when a caller set TEST_APP_ARGS. Until 2026-09-28 they were never
    # forwarded to test_ios.zsh, so an iOS file that needs `-rows 500` (P34) could not
    # be run through test.zsh at all -- and passing `--` to test.zsh stopped here with
    # "Unknown option". test_ios.zsh takes app arguments after `--`.
    # app 參數(當呼叫端設了 TEST_APP_ARGS 時)。2026-09-28 之前它們從未被轉給 test_ios.zsh,因此一份需要
    # `-rows 500` 的 iOS 檔案(P34)根本無法經由 test.zsh 執行——而把 `--` 交給 test.zsh 則會在這裡以
    # 「Unknown option」停下。test_ios.zsh 在 `--` 之後接收 app 參數。
    if [ -n "${TEST_APP_ARGS:-}" ]; then
        args+=(-- "${(@Q)${(z)TEST_APP_ARGS}}")
    fi
    exec zsh "$script_dir/test_ios.zsh" "$app" "${args[@]}"
}

run_android() {
    local -a args
    args=("${(@f)$(delegated_args)}")
    exec zsh "$script_dir/test_android.zsh" "$app" "${args[@]}"
}

case "$target" in
    wsl) run_wsl ;;
    windows) run_windows ;;
    macos) run_macos ;;
    ios) run_ios ;;
    android) run_android ;;
    both) run_wsl; printf '\n'; run_windows ;;
    *) printf 'Unknown target: %s\n' "$target" >&2; exit 64 ;;
esac

# The counter `capture` keeps is read HERE. Until now it was written and never
# read: the comment above capture() said the failures were "counted for the
# summary", the increment was there, and nothing anywhere printed the total.
# test_ios.zsh (line 373) and test_android.zsh (line 561) both have this line;
# this file had only half of the pattern.
#
# It is a total, not a diagnosis. Which kind of failure each one was -- no image
# at all, or an image rejected on content -- is said by capture() at the moment
# it happens, with the file name and the non-black fraction. This line exists so
# that a run whose pictures did not come out cannot end looking like one whose
# pictures did, which is the same failure mode in a different place.
#
# `ios` and `android` do not reach it: run_ios and run_android use `exec`, and
# the script they hand over to prints its own count.
#
# capture 所維護的計數器在此被讀取。在此之前它只被寫入、從未被讀取：capture() 上方的註解說這些失敗
# 會「計入摘要」，遞增也確實在那裡，卻沒有任何地方印出總數。test_ios.zsh（第 373 行）與
# test_android.zsh（第 561 行）都有這一行；本檔只有這個模式的一半。
#
# 它是總數，不是診斷。每一次失敗屬於哪一種——完全沒有影像，或影像因內容被否決——由 capture() 在事發
# 當下說明，並附上檔名與非黑像素比例。這一行存在的理由是：一次沒有拍出照片的執行，不該在結束時看起來
# 像有拍出照片的執行——那是同一種失敗模式換了個位置。
#
# `ios` 與 `android` 不會走到這裡：run_ios 與 run_android 使用 `exec`，而它們交棒過去的腳本會印出
# 自己的計數。
if [ "$screenshot_failures" -gt 0 ]; then
    printf '\n!! %d screenshot(s) did not succeed; the "!!" lines above say which kind each was.\n' \
        "$screenshot_failures" >&2
fi

# Every capture failing is a failed run, not a quiet one -- the same shape as the
# replay check below. Measured 2026-10-14: P76 under WSLg exited 0 four times
# while every screenshot was 0.0% non-black, because WSLg had fallen into
# "[WARN:COPY MODE]"; the runs read as passes and had verified nothing. Some
# captures failing still exits as before: the ones that came out can be read.
# 每一張截圖都失敗，就是一次失敗的執行，而不是一次安靜的執行——與下方的重放檢查同一個形狀。2026-10-14
# 實測：WSLg 落入「[WARN:COPY MODE]」時，P76 在 WSLg 下四次都以 0 結束，而每張截圖都是 0.0% 非黑；那些
# 執行讀起來像通過，實際上什麼都沒驗證到。只有部分截圖失敗時照舊結束：拍出來的那些仍然可以讀。
# Except when the file says `# expect: process-exits` and the app did end itself: a window that closes
# quickly is gone before the first screenshot. P75-close-the-window failed here on Windows GTK (run
# 51494855384) although its close handler had run. If the window stays, check_process_exit is UNMET.
# 例外：檔案寫了 `# expect: process-exits`,而 app 確實自己結束：很快就關閉的視窗在第一張截圖之前就不在了。
# P75-close-the-window 在 Windows GTK 上因此失敗(run 51494855384),儘管它的關閉處理已經執行。視窗若留著,check_process_exit 會是 UNMET。
if [ "$app_ended_as_expected" -eq 0 ] && [ "$screenshot_attempts" -gt 0 ] && [ "$screenshot_failures" -eq "$screenshot_attempts" ]; then
    printf '!! every screenshot of this run failed (%d of %d); nothing was verified.\n' \
        "$screenshot_failures" "$screenshot_attempts" >&2
    printf '!! 本次執行的每一張截圖都失敗(%d / %d);沒有驗證到任何東西。\n' \
        "$screenshot_failures" "$screenshot_attempts" >&2
    if [ "$copy_mode_seen" -eq 1 ]; then
        printf '!! WSLg is in COPY MODE. Run `wsl --shutdown` (it stops everything in WSL),\n' >&2
        printf '!! then run this test again. / WSLg 處於 COPY MODE:執行 `wsl --shutdown`(會停止 WSL 內的一切)後重跑。\n' >&2
    fi
    exit 7
fi

# A replay that did not run is a failed test, not a quiet one. Measured
# 2026-10-08: `--actionfile P69-narrator-walk.actions` from the repo root named a
# file that did not exist, the app logged "-actionfile: failed ... The file
# doesn't exist", the window sat for 30 s untouched, and test.zsh exited 0.
# print_actionfile_report counts a report with no "replayed" line, or a
# "failed" one; exit 6 says so.
# 一次沒有執行的重放就是失敗的測試，而不是安靜的測試。2026-10-08 實測：在 repo 根目錄下
# `--actionfile P69-narrator-walk.actions` 指向一個不存在的檔案,app 記下「-actionfile: failed ... The file
# doesn't exist」,視窗原封不動地停了 30 秒，而 test.zsh 以 0 結束。print_actionfile_report 會計入
# 沒有「replayed」那一行、或有「failed」那一行的報告;以 exit 6 表明。
if [ "$replay_failures" -gt 0 ]; then
    printf '\n!! the action file did not replay to the end; see "Action file report" above.\n' >&2
    exit 6
fi

# A replay that ran but never logged what its action file expects is a failed
# test too; see check_expectation. Exit 8, after the replay check above,
# so a replay that did not run is reported as that.
# 重放有跑完，卻沒有記下動作檔預期的那一行，也是失敗的測試；見 check_expectation。exit 8 放在上面的
# 重放檢查之後，所以沒有跑完的重放仍以那個原因回報。
if [ "$expect_failures" -gt 0 ]; then
    printf '\n!! the run never logged what the action file expects; see "expect: UNMET" above.\n' >&2
    exit 8
fi

# The screen an action-file run used, when it was not the one the files assume;
# see check_screen_macos. Exit 9, after the checks above.
# 動作檔執行用的螢幕不是檔案所假設的那個時;見 check_screen_macos。exit 9,放在上面的檢查之後。
if [ "$screen_failures" -gt 0 ]; then
    printf '\n!! the replay ran on another screen, or its window at another place, than the action files assume; see "screen:" and "window:" above.\n' >&2
    exit 9
fi
