#!/usr/bin/env zsh
# P132's bench log on the iOS Simulator or an Android emulator: fifteen of the settings of
# ci_p132_bench.zsh (the window sizes mean nothing on a phone), passed as `-bench SPEC` (neither harness hands the app an environment),
# each launched through test_ios.zsh or test_android.zsh for SECONDS, and the last
# `P132 BENCH` line read from the app's stdout (iOS) or logcat (Android). A log, not a
# verdict: the runners have no GPU, so compare only with the same job's earlier runs.
# Always exits 0; a setting that logged nothing says so. P132 must already be built.
#   zsh testapp/test_support/ci_p132_bench_mobile.zsh --ios|--android LOG SECONDS
# P132 在 iOS 模擬器或 Android 模擬器上的 bench 紀錄:ci_p132_bench.zsh 設定中的十五個(視窗尺寸在手機上沒有意義),以 `-bench SPEC` 傳入(兩個 harness
# 都不把環境變數交給 app),各經 test_ios.zsh 或 test_android.zsh 執行 SECONDS 秒，從 app 的 stdout(iOS)或 logcat
# (Android)讀最後一行 `P132 BENCH`。只是紀錄，不是判定。一律以 0 結束。P132 必須已經建好。
set -uo pipefail
script_path="${0:A}"
testapp="${script_path:h:h}"
platform="${1:-}" log="${2:-}" limit="${3:-}"
if [[ ( "$platform" != --ios && "$platform" != --android ) || -z "$log" || -z "$limit" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
mkdir -p "${log:h}"
: > "$log"
adb="$(command -v adb || print -r -- "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}/platform-tools/adb")"
typeset -a settings
settings=(
    plain:4:anim:420x760 multiply:4:anim:420x760 hole:4:anim:420x760 small:4:anim:420x760
    plain:100:anim:420x760 hole:100:anim:420x760 plain:100:anim:420x760:list hole:100:anim:420x760:list
    plain:2:busy:420x760 hole:2:busy:420x760 plain:8:busy:420x760
    plain:2:busy:420x760:c128 plain:2:busy:420x760:c256 plain:8:busy:420x760:c128 plain:8:busy:420x760:c256
)
# Each run also leaves screenshots, among them a p132-*-final-* one; they are moved to screenshots/p132-bench
# at the end, so the pixel checks read only the real P132 run (CI 48075825256 read a bench capture: 0 gradients).
# 每次執行也會留下截圖，其中包含 p132-*-final-*;結束時移到 screenshots/p132-bench,讓像素檢查只讀到真正的 P132 執行
# (CI 48075825256 讀到 bench 的截圖:0 個漸層)。
shots="$testapp/output/screenshots"
typeset -a shots_before shots_after
shots_before=("$shots"/p132-*(N))
missing=0
for setting in "${settings[@]}"; do
    started=$(date +%s)
    line=""
    if [[ "$platform" == --ios ]]; then
        rm -f "$testapp/output/p132-ios-stdout.log"
        zsh "$testapp/test_ios.zsh" P132 --no-build --stdout --showtime "$limit" -- --debug -bench "$setting" \
            > "${log:r}-run.txt" 2>&1
        line="$(grep -a 'P132 BENCH' "$testapp/output/p132-ios-stdout.log" 2>/dev/null | tail -1 | tr -d '\r')"
    else
        "$adb" logcat -c >/dev/null 2>&1
        TEST_APP_ARGS="--debug -bench $setting" zsh "$testapp/test_android.zsh" P132 --no-build --showtime "$limit" \
            > "${log:r}-run.txt" 2>&1
        line="$("$adb" logcat -d 2>/dev/null | grep -a 'P132 BENCH' | tail -1 | sed -E 's/^.*(P132 BENCH)/\1/' | tr -d '\r')"
    fi
    if [[ -z "$line" ]]; then
        line="P132 BENCH $setting n/a (nothing logged in ${limit}s)"
        (( missing++ ))
    fi
    printf '%s | %ss with launch\n' "$line" "$(( $(date +%s) - started ))" | tee -a "$log"
done
shots_after=("$shots"/p132-*(N))
for shot in ${shots_after:|shots_before}; do
    mkdir -p "$shots/p132-bench" && mv "$shot" "$shots/p132-bench/"
done
printf '%s settings, %s without a number\n' "${#settings}" "$missing" | tee -a "$log"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    { printf '### P132 bench %s (a log, not a verdict)\n\n```\n' "${platform#--}"; cat "$log"; printf '```\n'; } >> "$GITHUB_STEP_SUMMARY"
fi
exit 0
