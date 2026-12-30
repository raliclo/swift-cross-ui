#!/usr/bin/env zsh
# Build, package, install, and launch one SwiftCrossUI test app on iOS Simulator.
#
# The copied executable is deliberately renamed to `debugTarget`. Keeping the
# executable and bundle identifier stable makes repeated Pn runs comparable and
# avoids leaving one installed app per test target on the simulator.
#
# 建置、封裝、安裝並啟動一支 SwiftCrossUI iOS Simulator 測試 app。
#
# 複製進去的執行檔固定重新命名為 `debugTarget`。固定執行檔與 Bundle identifier
# 可讓多次 Pn 測試保持可比較，也避免 Simulator 中每支測試各留一個已安裝 app。

set -euo pipefail

script_path="${0:a}"
script_dir="${script_path:h}"
repo_root="${script_dir:h}"
output_dir="$script_dir/output"
template_dir="$script_dir/iosContainer/appTemplate.app"
bundle_root="$script_dir/.bundledApp"
xctest_template="$script_dir/iosContainer/xcodeTestRunner"
xctest_project="$script_dir/iosContainer/xcodeTestRunnerProject"
app_name="debugTarget"
bundle_id="dev.swiftcrossui.testapp.debugTarget"
device_name="${IOS_SIM_DEVICE:-swift-cross-ui}"
showtime_seconds=30
do_build=1
action_file=""
expect_source=""  # the action file whose `# expect:` lines are checked at the end / 結尾檢查其 `# expect:` 行的動作檔
dump_tree=0
keep_stdout=0
sleep_only_file=""
sleep_only_rows=0
app_args=()

usage() {
    cat <<EOF_USAGE
Usage: ${script_path:t} <P0..Pn> [options] [-- app arguments]

Builds the selected Pn for the iOS Simulator, copies its executable into
testapp/iosContainer/appTemplate.app as debugTarget, installs it, and launches it.

Options:
  -n, --no-build             Reuse output/<Pn>-ios.app/<Pn> already built for iOS.
  --showtime <seconds>       Keep the app running for this long; default: 30.
  --no-showtime              Return immediately after launch.
  --device <name|UDID>       Simulator device; default: $device_name.
  --actionfile <path>        Replay CSV through XCUITest after launch.
  --stdout                   Keep the app's stdout in output/<pn>-ios-stdout.log
                             without the XCUITest runner (for apps that run
                             their own steps; the runner's attach stalls them).
  --dump-tree                Print the accessibility tree (the only external
                             view of it on iOS) before the replay.
  --debug                    Pass --debug to the Pn app.
  -h, --help                 Show this help.

Examples:
  zsh testapp/test_ios.zsh P14
  zsh testapp/test_ios.zsh P14 --no-build --showtime 10
  zsh testapp/test_ios.zsh P14 -- --debug
EOF_USAGE
}

if [ "$#" -eq 0 ]; then
    usage >&2
    exit 64
fi

if [ "$1" = -h ] || [ "$1" = --help ]; then
    usage
    exit 0
fi

target="$1"
shift
case "$target" in
    p*) target="${target:u}" ;;
esac
# Accepts the variant names too, not just P<digits>.
#
# `P<->` is a zsh number-range glob, so it matched P0 through P41 and rejected
# P15-DARK, P17-DOE and P6-v2 -- three apps that exist in the tree, build, and
# have nothing wrong with them. They could never be replayed by the
# repository's own tooling, which is a tooling limit reading as an app limit.
#
# The check is now against the tree: if `testapp/<name>.swift` exists, the name
# is a test target. That cannot drift from the app list, which the glob did the
# moment a variant was added.
#
# 也接受變體名稱，而不只是 P<數字>。
#
# `P<->` 是 zsh 的數字範圍 glob，因此它匹配 P0 到 P41，卻拒絕了 P15-DARK、P17-DOE 與 P6-v2
# ——那是樹中確實存在、建得起來、也沒有任何問題的三支 app。它們永遠無法被本儲存庫自己的工具重放，
# 而那是一個「讀起來像 app 限制」的工具限制。
#
# 現在改為對照樹本身檢查：若 `testapp/<name>.swift` 存在，該名稱即是一個測試目標。這樣就不會與
# app 清單產生漂移——而每當有人新增一個變體，那個 glob 就會立刻漂移。
if [ ! -f "$script_dir/$target.swift" ]; then
    printf 'Invalid test target: %s\n' "$target" >&2
    usage >&2
    exit 64
fi

while [ "$#" -gt 0 ]; do
    case "$1" in
        -n|--no-build) do_build=0; shift ;;
        --showtime)
            if [ "$#" -lt 2 ] || ! [[ "$2" == <-> ]]; then
                printf 'Invalid --showtime value\n' >&2
                exit 64
            fi
            showtime_seconds="$2"
            shift 2
            ;;
        --no-showtime) showtime_seconds=0; shift ;;
        --device)
            if [ "$#" -lt 2 ] || [ -z "$2" ]; then
                printf '%s\n' '--device requires a name or UDID' >&2
                exit 64
            fi
            device_name="$2"
            shift 2
            ;;
        --actionfile)
            if [ "$#" -lt 2 ] || [[ "$2" == -* ]]; then
                candidates=("$script_dir/actions/ios/$target"-*.actions(N))
                if [ "${#candidates}" -ne 1 ]; then
                    printf 'Provide an iOS action file; no unique default exists for %s.\n' "$target" >&2
                    exit 64
                fi
                action_file="${candidates[1]}"
                shift
            else
                action_file="$2"
                shift 2
            fi
            ;;
        --actionfile=*) action_file="${1#*=}"; shift ;;
        # The accessibility tree, printed by the XCUITest runner before it
        # replays anything. It is the only EXTERNAL view of that tree on iOS --
        # macOS has ax_dump and Android has uiautomator dump, and an app
        # describing itself is not the same evidence. Off by default: the dump
        # is long.
        # 由 XCUITest runner 在重放任何東西之前印出的無障礙樹。這是 iOS 上對那棵樹唯一的**外部**
        # 視角——macOS 有 ax_dump、Android 有 uiautomator dump,而「app 自己描述自己」不是同一種
        # 證據。預設關閉:那份輸出很長。
        --dump-tree) dump_tree=1; shift ;;
        --stdout) keep_stdout=1; shift ;;
        --debug) app_args+=(--debug); shift ;;
        --)
            shift
            app_args+=("$@")
            break
            ;;
        -h|--help) usage; exit 0 ;;
        *)
            printf 'Unknown option: %s\n' "$1" >&2
            usage >&2
            exit 64
            ;;
    esac
done

if [ "$(uname -s)" != Darwin ]; then
    printf '%s\n' 'test_ios.zsh requires macOS.' >&2
    exit 1
fi

if [ ! -d "$template_dir" ]; then
    printf 'Missing iOS app template: %s\n' "$template_dir" >&2
    exit 1
fi

if [ -n "$action_file" ] && [ ! -f "$action_file" ]; then
    printf 'Missing iOS action file: %s\n' "$action_file" >&2
    exit 1
fi
if [ -n "$action_file" ]; then
    action_file="${action_file:A}"

    # Staged onto the boot volume, because the XCUITest runner is sandboxed and
    # this checkout is not on a volume it can read.
    #
    # `IOS_ACTION_FILE` is read inside the test process, which runs under the
    # Simulator's sandbox. A path under /Volumes -- an external volume, which is
    # where this repository lives -- fails there with
    # `NSCocoaErrorDomain Code=256 "couldn't be opened"`. That is a permission
    # result, not a missing file: the same absolute path opens fine from the
    # shell, and copying the file to /tmp and passing that made the identical
    # run replay three actions and pass.
    #
    # **This is why iOS carried 45 `unverified` cells rather than results.** Not
    # "nobody recorded a run" -- runs were attempted and the replay could never
    # have worked from here. It left no trace anyone read: of the 47 iOS logs in
    # output/, none contains a replay line, and until the runner was given one
    # to print there was nothing to notice its absence by.
    #
    # Copied rather than symlinked, because a symlink into /Volumes resolves to
    # /Volumes and the sandbox refuses it just the same.
    #
    # 先暫存到開機磁碟區,因為 XCUITest 的 runner 在沙盒中執行,而這份 checkout 位於一個它讀不到的
    # 磁碟區上。
    #
    # `IOS_ACTION_FILE` 是在測試行程內讀取的,而該行程在 Simulator 的沙盒之下執行。位於 /Volumes
    # 之下的路徑——一個外接磁碟區,也正是本 repository 所在之處——在那裡會以
    # `NSCocoaErrorDomain Code=256 "couldn't be opened"` 失敗。那是權限的結果,不是檔案遺失:同一個
    # 絕對路徑從 shell 開得起來,而把該檔複製到 /tmp 並改傳那個路徑之後,完全相同的執行重放了三個
    # 動作並通過。
    #
    # **這正是 iOS 帶著 45 個 `unverified` 格而非結果的原因。** 不是「沒有人記錄過執行」——執行是嘗試
    # 過的,而重放在此處根本不可能成功。它沒有留下任何被人讀到的痕跡:output/ 中的 47 份 iOS 日誌沒有
    # 任何一份含有重放行,而在這個 runner 被賦予一行可印的訊息之前,也沒有任何東西能讓人察覺它的缺席。
    #
    # 使用複製而非符號連結,因為指向 /Volumes 的符號連結會解析回 /Volumes,沙盒照樣拒絕。
    if [[ "$action_file" == /Volumes/* ]]; then
        staged_actions="${TMPDIR:-/tmp}/scui-ios-actions"
        mkdir -p "$staged_actions"
        cp "$action_file" "$staged_actions/${action_file:t}"
        action_file="$staged_actions/${action_file:t}"
        printf '==> Staged the action file at %s (the runner cannot read /Volumes)\n' "$action_file"
    fi
fi

# One iOS run at a time: the simulator, .compile-work-ios and testapp/.bundledApp
# (whose .xctestrun is edited per run) are shared; see test_support/platform_lock.zsh.
# 一次只跑一個 iOS:simulator、.compile-work-ios 與 testapp/.bundledApp(每次都改寫其 .xctestrun)是共用的。
source "$script_dir/test_support/platform_lock.zsh" ios
source "$script_dir/test_support/ios_alternate_icons.zsh"

if [ "$do_build" -eq 1 ]; then
    printf '==> Building %s for the iOS Simulator\n' "$target"
    # SCUI_DEBUG=1, as the Android and macOS paths already do.
    #
    # Without it this rebuild silently replaced a debug build with one that has
    # no debug features at all: `DebugFeatures.isCompiledIn` was false, so
    # action-file replay and the view-mode button were compiled out. Measured
    # 2026-09-02 -- an NSLog in the button's install path reported
    # `isCompiledIn=0` after a `SCUI_DEBUG=1 compile.zsh -ios` build, because
    # this line had rebuilt over it.
    #
    # The failure is silent in the worst way: `--actionfile` still parses and
    # the run still reports success, it simply replays nothing.
    #
    # 加上 SCUI_DEBUG=1，與 Android 及 macOS 的路徑一致。
    #
    # 少了它，這次重建會靜默地把一個 debug 建置換成一個完全沒有 debug 功能的建置：
    # `DebugFeatures.isCompiledIn` 為 false，因此動作檔重放與檢視模式按鈕都被編譯掉了。
    # 2026-09-02 實測——在按鈕安裝路徑中放入 NSLog，於一次 `SCUI_DEBUG=1 compile.zsh -ios` 建置之後
    # 仍回報 `isCompiledIn=0`，因為這一行把它重建覆蓋掉了。
    #
    # 這種失敗以最糟的方式保持沉默：`--actionfile` 仍會被解析、執行仍回報成功，只是什麼都沒有重放。
    SCUI_DEBUG=1 zsh "$script_dir/compile.zsh" -ios "$target"
fi

source_app="$output_dir/${target}-ios.app/$target"
if [ ! -f "$source_app" ]; then
    printf 'Missing iOS executable: %s\n' "$source_app" >&2
    printf 'Build it first with: zsh testapp/compile.zsh -ios %s\n' "$target" >&2
    exit 1
fi

# Keep one reusable assembled bundle in the checkout. This avoids copying a
# large temporary tree on every run; only the selected Pn executable is replaced.
# 在 checkout 中保留一份可重複使用的 assembled Bundle，避免每次執行都複製大型暫存樹；
# 每次只替換所選 Pn 的執行檔。
bundle_dir="$bundle_root/$app_name.app"
mkdir -p "$bundle_dir"
cp "$template_dir/Info.plist" "$bundle_dir/Info.plist"
cp "$template_dir/PkgInfo" "$bundle_dir/PkgInfo"
rm -f "$bundle_dir/$app_name"
cp "$source_app" "$bundle_dir/$app_name"
chmod +x "$bundle_dir/$app_name"

# The executable is replaced after the template was copied. Ad-hoc signing is
# sufficient for an iOS Simulator app and makes the generated bundle installable
# even when the source Pn bundle was signed under a different identity.
# 複製 template 後才替換執行檔。iOS Simulator 使用 ad-hoc signing 即可；即使來源 Pn
# 以不同 identity 簽署，重新簽署仍可讓產生的 Bundle 正常安裝。
ios_add_alternate_icons "$bundle_dir" "$target"  # windowIcon on iOS; see that file / iOS 的 windowIcon,見該檔
codesign --force --deep --sign - "$bundle_dir" >/dev/null

printf '==> Booting Simulator: %s\n' "$device_name"
xcrun simctl boot "$device_name" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$device_name" -b
# Which iPhone this run is on, said before anything is replayed: every action file
# is measured on one screen (install_tools_ios.zsh pins iPhone 17 Pro Max, 440 x 956 pt,
# 2026-11-14), and a run on another device reads the same coordinates elsewhere.
# 在重放之前說出這次執行在哪一台 iPhone 上：每份動作檔都在同一個螢幕上量(install_tools_ios.zsh 固定為 iPhone 17 Pro Max,
# 440 x 956 pt,2026-11-14),換一台裝置，同樣的座標就落在別處。
sim_type="$(xcrun simctl list devices -j 2>/dev/null | jq -r --arg n "$device_name" '[.devices | to_entries[] | .key as $r | .value[] | select(.name == $n or .udid == $n) | "\(.deviceTypeIdentifier | sub(".*SimDeviceType\\."; "") | gsub("-"; " ")) on \($r | sub(".*SimRuntime\\."; ""))"] | first // "unknown"')"
printf '==> Simulator: %s is an %s\n' "$device_name" "$sim_type"
# The iPhone the action files assume (install_tools_ios.zsh pins it). A different one
# fails the run on CI (exit 9, as on the desktop platforms) and is a warning locally.
# 動作檔假設的 iPhone(由 install_tools_ios.zsh 固定)。不同時 CI 上判失敗(exit 9,與桌面平台相同),本機只警告。
expected_sim="${IOS_SIM_DEVICE_TYPE:-iPhone 17 Pro Max}"
if [[ "$sim_type" == "$expected_sim on "* ]]; then
    printf '==> screen: %s, as the action files assume\n' "$expected_sim"
elif [ -n "${CI:-}" ]; then
    printf '!! screen: %s, but the action files assume %s\n' "$sim_type" "$expected_sim" >&2
    exit 9
else
    printf '!! screen: %s, but the action files assume %s; captures will not match CI (a failure there)\n' "$sim_type" "$expected_sim" >&2
fi

if printf '%s' "$device_name" | grep -Eq '^[0-9A-Fa-f-]{36}$'; then
    destination="platform=iOS Simulator,id=$device_name"
else
    destination="platform=iOS Simulator,name=$device_name"
fi

log_dir="$output_dir"
log_file="$log_dir/ios-$target-debugTarget.log"
: > "$log_file"

# `log stream` reads the unified log from the simulator. It is kept separate
# from launch output so the runner can return while the app remains interactive.
# `--style compact` keeps the recorded lines readable in a source checkout.
# `log stream` 讀取 Simulator 的 unified log。它獨立於 launch 輸出執行，因此 runner
# 結束後 app 仍可互動；`--style compact` 讓記錄檔在 source checkout 中保持易讀。
(
    xcrun simctl spawn "$device_name" log stream --style compact \
        --predicate "process == \"$app_name\"" >> "$log_file" 2>&1
) &
log_pid=$!
sleep 1


# Screenshots, into the same place and with the same naming every other platform
# uses -- testapp/output/screenshots/<label>-<timestamp>.png -- so a run's
# evidence lands together whichever target produced it.
#
# Not through screenshot.zsh. That captures a display, and a display is the
# wrong thing here: what matters is the device's own framebuffer, which is a
# different image from "the Simulator window as composited on this Mac" and is
# available without Screen Recording permission. `simctl io ... screenshot` is honest about
# failing: measured exit 148 for an unknown device and 60 for a shut-down one,
# with no file left behind in either case.
#
# Failure is reported and counted, never swallowed, and never aborts the run --
# a screenshot is evidence, not the assertion. The file is checked for as well
# as the exit code, because a redirect creates the file whether or not anything
# was written to it.
#
# 截圖輸出至與其他所有平台相同的位置與命名方式——testapp/output/screenshots/<label>-<時間戳>.png
# ——如此一來，無論由哪個 target 產生，一次執行的證據都會落在一起。
#
# 不經由 screenshot.zsh。該腳本擷取的是「顯示器」，而在此處那是錯的對象：真正重要的是裝置自身的
# framebuffer，它與「Simulator 視窗在這台 Mac 上合成後的樣子」是不同的影像，且不需要螢幕錄製權限。
#
# 失敗會被回報並計數，不會被吞掉，也絕不中止執行——截圖是證據，而非斷言。除結束碼外亦檢查檔案是否
# 存在，因為重導向無論是否真的寫入內容都會建立該檔。
screenshot_failures=0
# The final screenshot, for `# expect: pixel` lines. / 最後一張截圖，供 `# expect: pixel` 行使用。
last_shot=""

capture() {
    local label="$1"
    local dir="$script_dir/output/screenshots"
    mkdir -p "$dir"
    # Not `path`. It is the zsh array tied to $PATH, so `local path=...` empties
    # the command search path for the rest of the function: xcrun is not found,
    # the capture "fails", and then `rm` is not found either -- the observed
    # symptom was "capture:12: command not found: rm". Same family as `status`,
    # which bit two commits ago, and this file's own notes name `path` first.
    # 不用 `path`。它是 zsh 中與 $PATH 綁定的陣列，因此 `local path=...` 會清空該函式其餘部分的
    # 命令搜尋路徑：找不到 xcrun，擷取遂「失敗」，接著連 `rm` 也找不到——實際觀察到的症狀是
    # 「capture:12: command not found: rm」。與兩個 commit 前咬過人的 `status` 同一族，而本檔自身
    # 的註解正是把 `path` 列在第一個。
    local shot="$dir/${label}-$(date +%Y%m%d-%H%M%S).png"

    # Captured to a temporary file and moved, never written straight into the
    # repository.
    #
    # simctl does not write as this process. On a checkout under /Volumes it
    # fails with "You don't have permission" / NSPOSIXErrorDomain code 1 --
    # Operation not permitted -- while the same command writing to /private/tmp
    # succeeds, and while this shell can create files in the destination
    # perfectly well. The volume is reachable to us and not to CoreSimulator, so
    # the move is done by the process that is allowed to do it.
    #
    # 先擷取至暫存檔再搬移，絕不直接寫入 repository。
    #
    # simctl 並非以本行程的身分寫入。當 checkout 位於 /Volumes 之下時，它會以
    # 「You don't have permission」/ NSPOSIXErrorDomain code 1（Operation not permitted）失敗；
    # 而同一道指令寫入 /private/tmp 則成功，且本 shell 在該目的地建立檔案毫無問題。該磁碟區對我們
    # 可及、對 CoreSimulator 不可及，因此改由「被允許的那一方」執行搬移。
    local staged
    staged="$(mktemp -t scui-shot)" || return 0

    local ready=0
    for attempt in {1..20}; do
        if xcrun simctl io "$device_name" screenshot "$staged" >/dev/null 2>&1 && [ -s "$staged" ]; then
            if [[ "$label" != *-1s ]] || zsh "$script_dir/test_support/image_has_content.zsh" "$staged" "${TEST_INITIAL_TEXT:-$target}"; then
                ready=1
                break
            fi
        fi
        sleep 0.5
    done
    if [ "$ready" -eq 1 ] \
        && [ -s "$staged" ] \
        && mv "$staged" "$shot"; then
        # mktemp creates 0600; the other platforms' screenshots are 0644 and
        # these sit in the same folder.
        # mktemp 建立的權限是 0600，而其他平台的截圖是 0644，且兩者位於同一資料夾。
        chmod 644 "$shot" 2>/dev/null || true
        last_shot="$shot"
        printf '==> Screenshot: %s (%s)\n' "${shot:t}" "$(sips -g pixelWidth -g pixelHeight "$shot" 2>/dev/null | awk '/pixelWidth/ {w=$2} /pixelHeight/ {h=$2} END {print w "x" h " px"}')"
        return 0
    fi

    rm -f "$staged" "$shot"
    screenshot_failures=$(( screenshot_failures + 1 ))
    printf '!! no screenshot from %s\n' "$device_name" >&2
    return 0
}

# `# fresh-install` in an action file uninstalls the app first, which also
# discards its scene sessions. iPadOS reopens every window an app had open when
# it last ran, so a file that opens a second window met two at launch on its
# next run, and restoring them crashed the Simulator's render server
# (P5 on iPad, 2026-10-02). Opt-in, because P0 and P59 assert on what an
# earlier run stored.
# 動作檔中的 `# fresh-install` 會先解除安裝 app,連同它的 scene session 一併丟棄。iPadOS 會重新打開
# app 上次執行時開著的每一個視窗，所以開了第二個視窗的檔案，下次執行時一啟動就有兩個視窗，而恢復它們
# 讓模擬器的渲染伺服器崩潰(iPad 上的 P5,2026-10-02)。採 opt-in,因為 P0 與 P59 要斷言前一次執行存下的東西。
# `# app-args: ...` in an action file adds those arguments to the app's launch, so
# a file can carry what its app needs: a self-running app takes `--steps-after 6`
# to start its steps after the runner has attached.
# 動作檔中的 `# app-args: ...` 把那些參數加到 app 的啟動參數上，讓檔案自己帶著 app 需要的東西：自行執行步驟的 app
# 以 `--steps-after 6` 讓步驟在 runner 附加之後才開始。
if [ -n "$action_file" ]; then
    for line in "${(@f)$(grep '^# app-args:' "$action_file")}"; do
        [ -n "$line" ] && app_args+=("${(@Q)${(z)${line#\# app-args:}}}")
    done
fi

# An action file that presses nothing -- only `sleep` rows, for an app that runs its
# own steps -- runs without the XCUITest runner, as --stdout does, for the sum of its
# sleeps. The runner would add nothing to such a file and takes from the app: with it
# attached, P105's removal drew 36-41 frames for a 1 s animation and ended 1.5-1.6 s
# after the change, against 61 frames and 1.03 s without it (2026-10-19). Rows are
# read through csv2, never split on commas.
# 一個動作都不按的動作檔——只有 `sleep` 列，給自己執行步驟的 app——不經 XCUITest runner 執行，與 --stdout 相同，
# 執行時間是它所有 sleep 的總和。runner 對這種檔案毫無貢獻，卻會拖慢 app:runner 附加時,P105 的移除在 1 秒的動畫裡
# 只畫了 36-41 幀，在改變後 1.5-1.6 秒才結束;沒有 runner 時是 61 幀、1.03 秒(2026-10-19)。各列經由 csv2 讀取，
# 從不以逗號切割。
if [ -n "$action_file" ]; then
    action_rows=("${(@f)$(grep -v '^#' "$action_file" | csv2 -si --headers 1 -r --json 2>/dev/null \
        | jq -r 'select(.fields) | "\(.fields.action) \(.fields.micros)"' 2>/dev/null)}")
    sleep_only=1
    row_count=0
    sleep_micros=0
    for row in "${action_rows[@]}"; do
        [ -n "$row" ] || continue
        row_count=$((row_count + 1))
        if [ "${row%% *}" = sleep ]; then
            sleep_micros=$((sleep_micros + ${${row#* }:-0}))
        else
            sleep_only=0
        fi
    done
    expect_source="$action_file"
    if [ "$sleep_only" -eq 1 ] && [ "$row_count" -gt 0 ]; then
        showtime_seconds=$(((sleep_micros + 999999) / 1000000))
        printf '==> %s presses nothing: running it without the XCUITest runner, stdout kept, for %ss\n' \
            "${action_file:t}" "$showtime_seconds"
        keep_stdout=1
        sleep_only_file="${action_file:t}"
        sleep_only_rows=$row_count
        action_file=""
    fi
fi

if [ -n "$action_file" ] && grep -q '^# fresh-install' "$action_file"; then
    printf '==> Uninstalling %s first (# fresh-install)\n' "$bundle_id"
    xcrun simctl uninstall "$device_name" "$bundle_id" 2>/dev/null || true
fi

# SCUI_UPDATE_STATS=1: the app reports its update timings; see below.
# SCUI_UPDATE_STATS=1:app 回報它的更新耗時；見下方。
if [ "${SCUI_UPDATE_STATS:-0}" = 1 ]; then
    app_args+=(--update-stats)
fi
printf '==> Installing %s as %s\n' "$target" "$bundle_id"
xcrun simctl install "$device_name" "$bundle_dir"
# `# grant-permissions: location` and `# reset-permissions: location` in an action file: permissions
# granted, or forgotten, with simctl privacy after the install, by simctl's own names (P147). Every
# test app has the same bundle identifier, so what an earlier one was granted is still there.
# 動作檔中的 `# grant-permissions: location` 與 `# reset-permissions: location`:安裝後以 simctl privacy 授予或清除權限，使用
# simctl 自己的名稱(P147)。每支測試 app 的 bundle identifier 都相同，所以先前授予的權限仍在。
if [ -n "${expect_source:-}" ]; then
    for verb in reset grant; do
        for service in ${=${"$(grep -m1 -E "^# *$verb-permissions:" "$expect_source" || true)"#*:}}; do
            printf '==> simctl privacy %s %s\n' "$verb" "$service"
            xcrun simctl privacy "$device_name" "$verb" "$service" "$bundle_id"
        done
    done
fi
if [ -z "$action_file" ] && [ "$keep_stdout" -eq 1 ]; then
    # The app's stdout kept without the XCUITest runner, for apps that run their own
    # steps: the runner attaches about 2 s after launch and its accessibility
    # snapshot holds the app's main thread for most of a second (P104, P105,
    # 2026-10-19), which an animation measured at that moment reads as lost frames.
    # Through a pty, as on the action-file path below, and for the same reason.
    # 不經 XCUITest runner 保留 app 的 stdout,給自己執行步驟的 app 用:runner 在啟動約 2 秒後附加，它擷取無障礙樹時
    # 會佔住 app 的主執行緒將近一秒(P104、P105,2026-10-19),當下量測的動畫會把它讀成掉幀。經由 pty,與下方動作檔
    # 路徑相同，理由也相同。
    app_stdout="$output_dir/${target:l}-ios-stdout.log"
    rm -f "$app_stdout"
    printf '==> Launching %s, stdout in %s\n' "$bundle_id" "${app_stdout:t}"
    xcrun simctl launch --console-pty --terminate-running-process \
        "$device_name" "$bundle_id" "${app_args[@]}" > "$app_stdout" 2>&1 < /dev/null &
    sleep 1
    capture "${target:l}-ios-1s"
elif [ -z "$action_file" ]; then
    printf '==> Launching %s\n' "$bundle_id"
    xcrun simctl launch "$device_name" "$bundle_id" "${app_args[@]}"
    sleep 1
    capture "${target:l}-ios-1s"
fi

if [ -n "$action_file" ]; then
    xctest_root="$bundle_root/xcodeTestRunnerProject"
    mkdir -p "$xctest_root"
    cp -R "$xctest_project/iOSActionFileRunner.xcodeproj" "$xctest_root/"
    cp -R "$xctest_project/Host" "$xctest_root/"
    mkdir -p "$bundle_root/xcodeTestRunner"
    cp -R "$xctest_template/Tests" "$bundle_root/xcodeTestRunner/"
    xctest_build="$bundle_root/xcodeTestRunnerProject.build"
    printf '==> Replaying iOS action file: %s\n' "${action_file:t}"
    # SYMROOT and OBJROOT pinned, as compile.zsh pins them for the app (mistakes.md
    # entry 29). With Xcode's build location set to Custom, `-derivedDataPath`
    # alone does not decide where the products go: the runner compiled into the
    # custom folder while the Runner.app tested here stayed the one built on
    # 2026-09-22. Found 2026-09-29 when a new runner verb was "unsupported" -- the
    # source had it, the binary under test did not. No runner change between
    # 09-22 and then existed, so no earlier result was affected.
    # 釘住 SYMROOT 與 OBJROOT,與 compile.zsh 為 app 所做的相同(mistakes.md 第 29 條)。Xcode 建置位置設為 Custom 時,
    # 單靠 `-derivedDataPath` 決定不了產物放哪:runner 被編進自訂資料夾,而這裡拿來測的 Runner.app 一直是 2026-09-22 建的
    # 那一個。2026-09-29 一個新的 runner 動作被報成「不支援」時發現——原始碼有它,受測的二進位檔沒有。09-22 到那時之間
    # 沒有任何 runner 改動,所以先前的結果都不受影響。
    xcodebuild \
        -project "$xctest_root/iOSActionFileRunner.xcodeproj" \
        -scheme iOSActionFileRunner \
        -destination "$destination" \
        -derivedDataPath "$xctest_build" \
        SYMROOT="$xctest_build/Build/Products" \
        OBJROOT="$xctest_build/Build/Intermediates.noindex" \
        build-for-testing

    xctestrun_path="$(find "$xctest_build/Build/Products" -name '*.xctestrun' -print -quit)"
    if [ -z "$xctestrun_path" ]; then
        printf '%s\n' 'XCUITest build succeeded but no .xctestrun file was produced.' >&2
        exit 1
    fi

    # Keep Xcode's generated host as the UI-test target. The test method then
    # launches debugTarget by its fixed bundle identifier.
    # 保留 Xcode 產生的 host 作為 UI-test target；測試方法再依固定 Bundle identifier
    # 啟動 debugTarget。
    xcrun simctl install "$device_name" "$bundle_dir"
    # `# document-file: NAME` in an action file creates an empty Documents/NAME in the app's data
    # container after the install above, for an app that turns diagnostics on when such a file is
    # there (P78's p78-debug). Made here because a marker made before this script ran did not
    # survive the install: Documents was gone by the replay (P78, run 49980197356).
    # 動作檔中的 `# document-file: NAME` 在上面的安裝之後，於 app 的資料容器建立空的 Documents/NAME,給有這個
    # 檔案就開啟診斷的 app 用(P78 的 p78-debug)。在這裡建，是因為本腳本執行前建的標記撐不過安裝：重放時
    # Documents 已經不在了(P78,run 49980197356)。
    for document_line in "${(@f)$(grep '^# document-file:' "$action_file")}"; do
        document_name="${${document_line#\# document-file:}// /}"
        [ -n "$document_name" ] || continue
        document_dir="$(xcrun simctl get_app_container "$device_name" "$bundle_id" data)/Documents" || exit 1
        mkdir -p "$document_dir" && : > "$document_dir/$document_name" || exit 1
        printf '==> Created Documents/%s for %s (# document-file)\n' "$document_name" "$bundle_id"
    done
    # The app's own stdout, into a file. Without it every `[Pn]` diagnostic line an
    # app prints under --debug is lost on iOS, and "the tap missed" cannot be told
    # from "the tap landed and the state did not reach the view" (P24, 2026-09-28).
    # app 自己的 stdout 寫進檔案。少了它,app 在 --debug 下印出的每一行 `[Pn]` 診斷在 iOS 上都會遺失,
    # 「沒點到」與「點到了但狀態沒傳到 view」就分不出來(P24,2026-09-28)。
    # Through a pty, not `--stdout=file`: to a file Swift's print is fully buffered,
    # and the buffer dies with the app when the run ends -- measured, a --debug run
    # left eight lines, all from swift-log, which flushes, and none of the app's own.
    # A pty is line-buffered. `--console-pty` stays attached until the app exits, so
    # it runs in the background.
    # 經由 pty,而不是 `--stdout=檔案`:寫到檔案時 Swift 的 print 是全緩衝的,而緩衝區會在執行結束時
    # 隨 app 一起消失——實測一次 --debug 執行只留下八行,全部來自會 flush 的 swift-log,app 自己的一行都
    # 沒有。pty 是行緩衝的。`--console-pty` 會一直附著到 app 結束,因此放在背景執行。
    app_stdout="$output_dir/${target:l}-ios-stdout.log"
    rm -f "$app_stdout"
    # Not launched for a file whose first row is `terminate` (P78): the runner would end it at once, and
    # twice on 2026-12-23 it could not ("Failed to terminate", 60 s; jobs 158288064022 and 158302378803)
    # and P78 failed before it sent a URL. XCUIApplication.terminate() has nothing to do for an app that is not running.
    # 第一列是 `terminate` 的動作檔(P78)不先啟動 app:runner 會立刻結束它，而 2026-12-23 有兩次結束不了
    # (「Failed to terminate」,60 秒;job 158288064022 與 158302378803),P78 還沒送出 URL 就失敗。app 沒在執行時 terminate() 沒有事要做。
    if [ "${action_rows[1]%% *}" = terminate ]; then
        printf '==> %s starts with terminate: %s is not launched before it\n' "${action_file:t}" "$bundle_id"
        xcrun simctl terminate "$device_name" "$bundle_id" >/dev/null 2>&1 || true
    else
        xcrun simctl launch --console-pty --terminate-running-process \
            "$device_name" "$bundle_id" "${app_args[@]}" > "$app_stdout" 2>&1 < /dev/null &
        sleep 2
    fi
    /usr/libexec/PlistBuddy -c "Add :iOSActionFileRunner:TestingEnvironmentVariables:IOS_ACTION_FILE string $action_file" "$xctestrun_path" 2>/dev/null \
        || /usr/libexec/PlistBuddy -c "Set :iOSActionFileRunner:TestingEnvironmentVariables:IOS_ACTION_FILE $action_file" "$xctestrun_path"

    if [ "$dump_tree" -eq 1 ]; then
        /usr/libexec/PlistBuddy -c "Add :iOSActionFileRunner:TestingEnvironmentVariables:IOS_DUMP_TREE string 1" "$xctestrun_path" 2>/dev/null \
            || /usr/libexec/PlistBuddy -c "Set :iOSActionFileRunner:TestingEnvironmentVariables:IOS_DUMP_TREE 1" "$xctestrun_path"
    fi

    # Re-aiming, when asked for (ActionFileUITests.swift, `aim`): `IOS_AIM=record`
    # prints what each point is aimed at, `IOS_AIM_FILE` moves each point to where
    # those anchors are now. Deleted when unset, because the .xctestrun is reused and
    # a key left from the last run would re-aim this one. The file is staged for the
    # same reason the action file is.
    # 要求時才重新瞄準(ActionFileUITests.swift 的 `aim`):`IOS_AIM=record` 印出每個點瞄準的是什麼,
    # `IOS_AIM_FILE` 把每個點移到那些錨點現在的位置。未設定時刪除，因為 .xctestrun 會重複使用，上一次留下的
    # 鍵會讓這一次也被重新瞄準。該檔與動作檔基於同樣的理由先暫存。
    for aim_key in IOS_AIM IOS_AIM_FILE; do
        /usr/libexec/PlistBuddy -c "Delete :iOSActionFileRunner:TestingEnvironmentVariables:$aim_key" "$xctestrun_path" 2>/dev/null || true
        aim_value="${(P)aim_key:-}"
        [ -n "$aim_value" ] || continue
        if [ "$aim_key" = IOS_AIM_FILE ] && [[ "$aim_value" == /Volumes/* ]]; then
            mkdir -p "${TMPDIR:-/tmp}/scui-ios-actions"
            cp "$aim_value" "${TMPDIR:-/tmp}/scui-ios-actions/${aim_value:t}"
            aim_value="${TMPDIR:-/tmp}/scui-ios-actions/${aim_value:t}"
        fi
        /usr/libexec/PlistBuddy -c "Add :iOSActionFileRunner:TestingEnvironmentVariables:$aim_key string $aim_value" "$xctestrun_path"
    done

    # Where the runner writes a capture taken while a pointer rests. Under TMPDIR for
    # the reason the action file is staged there; emptied so an old capture is not
    # taken for this run's.
    # runner 在指標停留時擷圖的寫入位置。放在 TMPDIR 的理由與動作檔暫存相同;先清空，免得舊圖被當成這一次的。
    shot_dir="${TMPDIR:-/tmp}/scui-ios-shots"
    mkdir -p "$shot_dir"
    rm -f "$shot_dir"/hover-L*.png(N)
    /usr/libexec/PlistBuddy -c "Delete :iOSActionFileRunner:TestingEnvironmentVariables:IOS_SHOT_DIR" "$xctestrun_path" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :iOSActionFileRunner:TestingEnvironmentVariables:IOS_SHOT_DIR string $shot_dir" "$xctestrun_path"

    # `-derivedDataPath` here too. Without it the test step wrote its logs and
    # TestResults into ~/Library/Developer/Xcode/DerivedData under a new
    # iOSActionFileRunner-<hash> on each run: 166 of them on 2026-10-04, on the
    # system disk. With it they go beside the runner build and are reused.
    # 這裡也要 `-derivedDataPath`。少了它，測試這一步每跑一次就把日誌與 TestResults 寫進
    # ~/Library/Developer/Xcode/DerivedData 底下一個新的 iOSActionFileRunner-<hash>:2026-10-04 時有 166 個，
    # 都在系統碟上。加上之後它們放在 runner 建置旁邊，並且重複使用。
    xcodebuild test-without-building \
        -xctestrun "$xctestrun_path" \
        -destination "$destination" \
        -derivedDataPath "$xctest_build" \
        -only-testing:iOSActionFileRunner/ActionFileUITests/testActionFile

    # What the runner captured while a pointer rested (a hover row with micros),
    # into the screenshots folder beside the final capture.
    # runner 在指標停留時(帶 micros 的 hover 列)擷下的畫面，搬到截圖資料夾，與最後擷圖放在一起。
    for shot in "$shot_dir"/hover-L*.png(N); do
        resting="$script_dir/output/screenshots/${target:l}-ios-${shot:t:r}-$(date +%Y%m%d-%H%M%S).png"
        mkdir -p "${resting:h}"
        mv "$shot" "$resting" && printf '==> Screenshot: %s\n' "${resting:t}"
    done
fi

if [ "$showtime_seconds" -gt 0 ]; then
    printf '==> Showing %s for %ss; press Ctrl-C to stop\n' "$target" "$showtime_seconds"
    trap 'kill "$log_pid" 2>/dev/null || true; wait "$log_pid" 2>/dev/null || true; exit 130' INT TERM
    sleep "$showtime_seconds"
fi

# The app's own update timings, when asked for (UpdateTimings.swift): the last
# cumulative line in its stdout, which is printed after updates go quiet, so wait
# a little for it. Whenever stdout is kept (app_stdout): an action file, --stdout, or a
# sleep-only file, which clears action_file and so was skipped until 2026-11-13.
# After the showtime wait: a sleep-only file's app does its steps, and prints this, during it.
# 要求時，取 app 自己的更新耗時(UpdateTimings.swift):它 stdout 中最後一行累計值；那一行在更新安靜後才印，
# 所以稍等一下。只要有保留 stdout(app_stdout)就讀：動作檔、--stdout,或只有 sleep 的動作檔(它會清掉 action_file,
# 2026-11-13 之前因此被略過)。
# 放在 showtime 等待之後：只有 sleep 的動作檔，app 在那段時間裡才跑完並印出這一行。
if [ "${SCUI_UPDATE_STATS:-0}" = 1 ] && [ -n "${app_stdout:-}" ]; then
    update_stats=""
    for _ in 1 2 3 4; do
        update_stats="$(grep -ao "update-stats: [^[:cntrl:]]*" "$app_stdout" 2>/dev/null | tail -1 || true)"
        [ -n "$update_stats" ] && break
        sleep 1
    done
    printf '==> %s\n' "${update_stats:-update-stats: none reported}"
elif [ "${SCUI_UPDATE_STATS:-0}" = 1 ]; then
    printf '==> %s\n' "update-stats: not collected (needs --actionfile or --stdout, which keep the app's stdout)"
else
    # Said, not left out: with no line at all, a run that never measured reads like an
    # app that never updated (2026-10-05, seven runs thrown away).
    # 明講，而不是不印：一行都沒有時，「根本沒在量」看起來就像「app 沒有更新」(2026-10-05,作廢七次)。
    printf '==> %s\n' "update-stats: off (set SCUI_UPDATE_STATS=1)"
fi

# The verdict a sleep-only file gets in place of the runner's `replayed` line: the
# app still running once the sleeps are over. sweep_apple.zsh reads replays from
# that line, so without it all 18 sleep-only iOS files read as failures on
# 2026-10-22 although every app had run its steps. A run whose app has gone by
# then says `failed`, as a runner replay would. Asked from the simulator's own
# launchctl, where a running app has a PID and a gone one "-".
# 只有 sleep 的動作檔，以「sleep 結束時 app 仍在執行」取代 runner 的 `replayed` 那一行。sweep_apple.zsh
# 從那一行讀取重放結果；少了它,2026-10-22 全部 18 份只有 sleep 的 iOS 動作檔都被判為失敗，雖然每支 app
# 都跑完了自己的步驟。屆時 app 已經不在的執行印 `failed`,與 runner 重放一致。以模擬器自己的 launchctl
# 查詢：執行中的 app 有 PID,已結束的是「-」。
if [ -n "$sleep_only_file" ]; then
    # Into variables first, then one grep that reads everything: under `set -o
    # pipefail` a `grep -q` that stops at the first match leaves the writer before
    # it with SIGPIPE, and the pipeline fails although the line was there -- the
    # first version of this check read every running app as gone (2026-10-22). It
    # also wrote "$bundle_id[", which zsh reads as a subscript; the braces stop that.
    # 先存進變數，再用一個讀完全部輸入的 grep:在 `set -o pipefail` 之下,`grep -q` 一找到就結束，
    # 前面的寫入端收到 SIGPIPE,整條管線即使找到了也算失敗——這個檢查的第一版把每支執行中的 app 都判為已結束(2026-10-22)。
    # 第一版還寫成 "$bundle_id[",zsh 會把它當成下標；加上大括號就不會。
    launchd_jobs="$(xcrun simctl spawn "$device_name" launchctl list 2>/dev/null || true)"
    app_job="$(print -r -- "$launchd_jobs" | grep -F "UIKitApplication:${bundle_id}[" || true)"
    if [[ "$app_job" == [0-9]* ]]; then
        printf -- '-actionfile: replayed %s (%d sleep rows without the runner; the app was still running after %ss)\n' \
            "$sleep_only_file" "$sleep_only_rows" "$showtime_seconds"
    else
        printf -- '-actionfile: failed %s: the app was not running after %ss (%d sleep rows without the runner)\n' \
            "$sleep_only_file" "$showtime_seconds" "$sleep_only_rows"
    fi
fi

capture "${target:l}-ios-final"

kill "$log_pid" 2>/dev/null || true
wait "$log_pid" 2>/dev/null || true
printf '==> Simulator log: %s\n' "$log_file"
if [ "$screenshot_failures" -gt 0 ]; then
    printf '!! %d screenshot(s) could not be taken\n' "$screenshot_failures" >&2
fi

# `# expect: log-contains <text>` lines of the action file, looked for in the app's
# stdout, which every launch above keeps except the plain one without an action file.
# Until 2026-12-23 a file that presses something was reported UNCHECKED and its row read
# as a pass, although its stdout was there. No stdout is still UNCHECKED. An unmet line ends
# the run with 8, as test_common.zsh and test_android.zsh do.
# 動作檔的 `# expect: log-contains <文字>` 行，在 app 的 stdout 裡尋找。除了沒有動作檔的一般啟動，上面每一種啟動都保留 stdout。
# 2026-12-23 之前，有按任何東西的動作檔即使有 stdout 也回報為 UNCHECKED,而那一列仍被讀成通過。沒有 stdout 時仍是 UNCHECKED。
# 未達成的行以 8 結束，與 test_common.zsh 及 test_android.zsh 相同。
expect_unmet=0
if [ -n "$expect_source" ] && [ -f "$expect_source" ]; then
    while IFS= read -r expectation; do
        expected_text="${expectation#\# expect: log-contains }"
        if [ ! -f "${app_stdout:-}" ]; then
            print -u2 -r -- "!! expect: UNCHECKED -- the app's stdout was not kept, so \"$expected_text\" was not looked for"
        elif grep -qaF -- "$expected_text" "$app_stdout"; then
            print -r -- "==> expect: MET -- the run logged \"$expected_text\""
        else
            print -u2 -r -- "!! expect: UNMET -- the run never logged \"$expected_text\""
            tail -120 "$app_stdout" | cut -c1-240 >&2
            expect_unmet=$((expect_unmet + 1))
        fi
    done < <(grep -E '^# expect: log-contains ' "$expect_source" || true)
fi
# `# expect: pixel` lines, judged against the final screenshot by test_support/png_pixel.py
# --expect, as test_common.zsh and test_android.zsh do. A simulator screenshot is the whole
# screen with no alpha and nothing behind the app, so a see-through form has nothing to read
# here. No final screenshot is UNMET. / 動作檔的 `# expect: pixel` 行，由 png_pixel.py --expect 對最後一張截圖
# 判定。模擬器截圖是整個螢幕、沒有 alpha、app 後方也沒有東西，透明的形式在此無從讀取。沒有最後一張截圖算 UNMET。
if [ -n "$expect_source" ] && [ -f "$expect_source" ]; then
    while IFS= read -r expectation; do
        pixel_status=0
        pixel_result="$(python3 -I "$script_dir/test_support/png_pixel.py" --expect \
            "${expectation#\# expect: pixel }" "$last_shot" 2>&1)" || pixel_status=$?
        if [ "$pixel_status" -eq 0 ]; then
            print -r -- "==> expect: MET -- $pixel_result"
        else
            print -u2 -r -- "!! expect: UNMET -- $pixel_result"
            expect_unmet=$((expect_unmet + 1))
        fi
    done < <(grep -E '^# expect: pixel ' "$expect_source" || true)
fi
if [ "$expect_unmet" -gt 0 ]; then
    exit 8
fi
