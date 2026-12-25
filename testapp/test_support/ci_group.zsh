#!/usr/bin/env zsh
# One group of ten test apps on one platform, for CI: build, replay every action file, judge.
#
#   zsh testapp/test_support/ci_group.zsh --linux P1-P10
#   --macos --macos-gtk4 --ios --android --linux --windows --windows-gtk4
#
# Runs the apps of that group that are in $PART_APPS (ci_plan.py's list for the job); with PART_APPS
# unset, every app of the group that has an action file for the platform. An app that does not build
# fails the group and the others still run. Every row of the sweep's table has to be a pass; the table
# is kept as output/<platform>-sweep-P1-P10.csv2, because the next group's sweep writes a new one.
# Exit 0 only when everything built and every row passed.
#
# 在一個平台上跑一組十支測試 app,供 CI 使用：建置、重放每一份動作檔、判定。跑的是該組中列在 $PART_APPS(ci_plan.py 給
# 這個工作的清單)裡的 app;沒有設定 PART_APPS 時，跑該組中每支有該平台動作檔的 app。某支 app 建置失敗會讓這一組失敗，其餘
# 照跑。結果表的每一列都必須是 pass;表會另存為 output/<平台>-sweep-P1-P10.csv2,因為下一組的 sweep 會重寫原檔。
# 全部建置成功且每一列都通過才以 0 結束。
set -uo pipefail

testapp="${0:A:h:h}"
output="$testapp/output"
usage() { print -u2 "usage: ci_group.zsh --macos|--macos-gtk4|--ios|--android|--linux|--windows|--windows-gtk4 P1-P10"; exit 64; }
[ "$#" -eq 2 ] || usage
platform="${1#--}" name="$2"
[[ "$name" =~ '^P([0-9]+)-P([0-9]+)$' ]] || usage
first="${match[1]}" last="${match[2]}"
[ "$first" -eq 1 ] && first=0  # P0 is in P1-P10 / P0 併入 P1-P10

build_env=() build_args=()
case "$platform" in
    macos) folder=mac ;;
    macos-gtk4) folder=mac build_args=(-gtk4) ;;
    ios) folder=ios build_args=(-ios) ;;
    android) folder=android ;;
    linux) folder=wsl build_env=(SCUI_DEBUG=1) ;;
    # Two compile jobs: four once cost the runner its memory (2026-11-10). / 兩個編譯工作:四個曾耗盡 runner 的記憶體。
    windows) folder=win build_env=(SCUI_DEBUG=1 SCUI_BUILD_JOBS=2) ;;
    windows-gtk4) folder=win build_env=(SCUI_DEBUG=1 SCUI_BUILD_JOBS=2) build_args=(-gtk4) ;;
    *) usage ;;
esac

wanted=(${=PART_APPS:-})
if (( ! $#wanted )); then
    for f in "$testapp"/P[0-9]*.swift(N:t:r); do
        files=("$testapp/actions/$folder/$f"-*.actions(N))
        (( $#files )) && wanted+=("$f")
    done
fi
apps=()
for app in $wanted; do
    [[ "$app" =~ '^P([0-9]+)' ]] || continue
    (( match[1] >= first && match[1] <= last )) && apps+=("$app")
done
if (( ! $#apps )); then
    print -u2 "!! $name on $platform: no app to run (PART_APPS=${PART_APPS:-unset})"
    exit 1
fi
print "==> $name on $platform: $apps"
mkdir -p "$output"
started=$SECONDS

# Built first: the sweep's limit per action file then covers the replay alone (2026-11-07). The
# Android sweep builds, packages and installs each app itself.
# 先建置,sweep 每份動作檔的時限就只涵蓋重放(2026-11-07)。Android 的 sweep 自己建置、打包並安裝每支 app。
# A build that could not fetch a package is tried again, three times in all: GitHub once refused an anonymous
# clone of swift-winui for a minute (run 51366543910). A compile error is not retried.
# 抓不到套件的建置會重試，共三次:GitHub 曾有一分鐘拒絕匿名 clone swift-winui(run 51366543910)。編譯錯誤不重試。
build() { # app
    local log="$output/build-$platform-$1.log" try
    for try in 1 2 3; do
        env $build_env zsh "$testapp/compile.zsh" $build_args "$1" 2>&1 | tee "$log"
        (( pipestatus[1] == 0 )) && return 0
        grep -qE 'Failed to clone repository|Could not resolve host|RPC failed|Connection (reset|timed out)' "$log" || return 1
        print "==> $1: a package could not be fetched (try $try of 3)"
        (( try < 3 )) && sleep 30
    done
    return 1
}
unbuilt=()
if [ "$platform" != android ]; then
    for app in $apps; do
        build "$app" || unbuilt+=("$app")
    done
fi
built=$(( SECONDS - started ))

# P147 needs a device that moves: the route runs beside the sweep and ends with this script. On macOS it
# must first say that the machine has location off, as a runner comes; that step then turns it on.
# P147 需要會移動的裝置：路線與 sweep 同時執行，並隨本腳本結束。在 macOS 上它必須先說出這台機器關閉了定位(runner 原本的狀態),
# 該步驟接著開啟定位。
before_status=0
if (( ${apps[(Ie)P147]} )); then
    case "$platform" in
        ios|android|windows*)
            zsh "$testapp/test_support/p147_route.zsh" "${platform%-gtk4}" > "$output/p147-route-$platform.log" 2>&1 < /dev/null &
            route=$!
            trap 'kill $route 2>/dev/null' EXIT
            ;;
        macos*)
            suffix="${platform#macos}"
            zsh "$testapp/test_support/ci_p147_p148_mac.zsh" "$output/P147$suffix" "$output/P148$suffix" \
                "$output/p147-p148" --before || before_status=$?
            ;;
    esac
fi

# P151 needs sensors that move; see p151_inject.zsh. The emulator is the one machine that has them in a sweep.
# P151 需要會變動的感測器；見 p151_inject.zsh。sweep 中只有模擬器有感測器。
if [[ "$platform" == android ]] && (( ${apps[(Ie)P151]} )); then
    zsh "$testapp/test_support/p151_inject.zsh" > "$output/p151-inject.log" 2>&1 < /dev/null &
    injector=$!
    trap 'kill $injector ${route:-} 2>/dev/null' EXIT
fi

# P152 needs someone who presses the camera app's buttons; see p152_android.zsh. / P152 需要有人按下相機 app 的按鈕；見 p152_android.zsh。
if [[ "$platform" == android ]] && (( ${apps[(Ie)P152]} )); then
    zsh "$testapp/test_support/p152_android.zsh" > "$output/p152-android.log" 2>&1 < /dev/null &
    presser=$!
    trap 'kill $presser ${injector:-} ${route:-} 2>/dev/null' EXIT
fi

case "$platform" in
    macos|macos-gtk4|ios) zsh "$testapp/sweep_apple.zsh" "--$platform" $apps ;;
    windows|windows-gtk4) zsh "$testapp/sweep_desktop.zsh" "--$platform" $apps ;;
    android)
        zsh "$testapp/sweep_android.zsh" --fresh $apps 2>&1 | tee "$output/android-sweep-stdout.txt"
        ;;
    linux)
        # openbox on Xvfb: without a window manager GTK drew no title bar (P2's #401 check, 2026-11-17).
        # The sweep starts once openbox has announced itself on the root window: a fixed 2 s wait let P101
        # start with no window manager and its window was never mapped (CI run 46517132332). dunst is the
        # notification server P137 posts through, the Secret Service is for P136 (2026-12-19).
        # Xvfb 上的 openbox:沒有視窗管理員時 GTK 不畫標題列(P2 的 #401 檢查)。openbox 在根視窗上宣告自己之後 sweep 才開始：
        # 固定等 2 秒曾讓 P101 在沒有視窗管理員時啟動，視窗從未映射(CI run 46517132332)。dunst 是 P137 所用的通知伺服器，
        # Secret Service 供 P136 使用。
        zsh "$testapp/test_support/with_secret_service.zsh" \
            xvfb-run --auto-servernum -s "-screen 0 1920x1080x24" zsh -c '
                openbox >/dev/null 2>&1 & dunst >/dev/null 2>&1 &
                for i in {1..60}; do
                    xprop -root _NET_SUPPORTING_WM_CHECK | grep -q "window id" && break; sleep 0.5
                done
                if ! xprop -root _NET_SUPPORTING_WM_CHECK | grep "window id"; then
                    print -u2 "openbox did not start within 30 s"; exit 1
                fi
                zsh "$0" --linux "$@"' "$testapp/sweep_desktop.zsh" $apps
        ;;
esac
sweep_status=$?

# The sweeps exit 0 whatever happened, so the rows decide. On Android a row passes when test_android.zsh
# exited 0 and the app launched, and the last count line has the verdict.
# sweep 無論結果都以 0 結束，所以由各列決定。Android 的一列在 test_android.zsh 以 0 結束且 app 有啟動時才通過，結論在最後那行計數。
table="$output/$platform-sweep.csv2"
total=0 passed=0
if [ -f "$table" ]; then
    cp "$table" "$output/$platform-sweep-$name.csv2"
    if [ "$platform" = android ]; then
        csv2 -r -i "$table"
        counts="$(grep -aE '^[0-9]+ launched, [0-9]+ did not' "$output/android-sweep-stdout.txt" | tail -1)"
        [[ "$counts" =~ '^([0-9]+) launched, ([0-9]+) did not' ]] &&
            passed="${match[1]}" total=$(( match[1] + match[2] ))
    else
        total=$(csv2 -r --json -i "$table" | grep -c '"record":' || true)
        passed=$(csv2 -r --json -i "$table" | grep -c '"result":"pass"' || true)
        csv2 -r --json -i "$table" | grep '"record":' | grep -v '"result":"pass"' || true
    fi
    rm -f "$table"  # so a sweep that stops early cannot be read as the previous group's / 避免提早中止的 sweep 被讀成上一組的結果
fi
verdict=pass
(( total > 0 && passed == total && ! $#unbuilt && sweep_status == 0 && before_status == 0 )) || verdict=FAIL
line="$name on $platform: $verdict -- $passed of $total action files pass"
(( $#unbuilt )) && line+="; did not build: $unbuilt"
(( sweep_status )) && line+="; the sweep exited $sweep_status"
(( before_status )) && line+="; P147 with location off exited $before_status"
line+=" (build $built s, all $(( SECONDS - started )) s)"
print "==> $line"
[ -z "${GITHUB_STEP_SUMMARY:-}" ] || print -r -- "- $line" >> "$GITHUB_STEP_SUMMARY"
[ "$verdict" = pass ]
