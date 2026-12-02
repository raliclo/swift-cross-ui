#!/usr/bin/env zsh
# Logs what blending over the window costs: P132 once per setting, its own ticks/s, CPU and
# memory read from its debug log, and how long one update takes. A log, not a verdict: the
# runner has no GPU and its numbers compare only with the same job's earlier runs. Always
# exits 0; a setting that logged nothing within SECONDS says so.
#   zsh testapp/test_support/ci_p132_bench.zsh LOG SECONDS COMMAND [ARGS...]
#   zsh testapp/test_support/ci_p132_bench.zsh --help
# SECONDS is a limit, not a wait: a 100-row VStack took 29 s to its first line on WinUI
# (2026-12-02) and a fixed 12 s read nothing, the others are done in about 10.
# 記錄在視窗之上混合的成本:P132 每個設定跑一次，從它自己的 debug log 讀取每秒更新次數、CPU 與記憶體，以及一次更新的耗時。
# 只是紀錄，不是判定:runner 沒有 GPU,數字只能和同一個工作先前的執行比較。一律以 0 結束；SECONDS 內沒有記到數字的設定會寫明。
# SECONDS 是上限而不是固定等待：WinUI 上 100 列的 VStack 要 29 秒才有第一行(2026-12-02),固定等 12 秒什麼都讀不到，其他約 10 秒。
set -uo pipefail
script_path="${0:A}"
if [[ "${1:-}" == --help || $# -lt 3 ]]; then sed -n '2,12p' "$script_path" | sed 's/^# \{0,1\}//'; exit 0; fi
log="$1" limit=$2
shift 2
# A -gtk4 exe needs GTK's bin directory to start at all. / -gtk4 的 exe 要有 GTK 的 bin 目錄才能啟動。
if [[ "$1" == *-gtk4.exe ]]; then
    source "${script_path:h}/gtk_runtime.zsh"
    export PATH="$(scui_gtk_runtime_path):$PATH"
fi
events="${TMPDIR:-/tmp}/p132-bench.$$"
mkdir -p "$events" "${log:h}"
: > "$log"
# macOS: every other app is hidden while P132 runs and shown again at exit, so its window is
# on screen for a recording (a bare launch opens behind the active app; 2026-12-02).
# macOS:P132 執行期間隱藏其他所有 app,結束時再顯示，讓它的視窗在錄影中看得到(直接啟動會開在作用中 app 的後面;2026-12-02)。
if [[ "$OSTYPE" == darwin* ]]; then
    hide_state="${TMPDIR:-/tmp}/p132-bench-hidden.$$"
    xcrun swift "${script_path:h}/mac_hide_others.swift" hide "$hide_state" || true
    trap 'xcrun swift "${script_path:h}/mac_hide_others.swift" unhide "$hide_state"; rm -f "$hide_state"' EXIT
fi
typeset -a settings
settings=(
    plain:4:anim:420x760 multiply:4:anim:420x760 hole:4:anim:420x760 small:4:anim:420x760
    plain:100:anim:420x760 hole:100:anim:420x760 plain:100:anim:420x760:list hole:100:anim:420x760:list
    plain:4:anim:1200x700 hole:4:anim:1200x700 plain:4:anim:1521x778 hole:4:anim:1521x778
    plain:2:busy:420x760 hole:2:busy:420x760 plain:8:busy:420x760
    plain:2:busy:420x760:c128 plain:2:busy:420x760:c256 plain:8:busy:420x760:c128 plain:8:busy:420x760:c256
)
missing=0
native="$events"; command -v cygpath >/dev/null 2>&1 && native="$(cygpath -m "$events")"
for setting in "${settings[@]}"; do
    rm -f "$events/p132-debug-events.log"
    P132_BENCH="$setting" SCUI_UPDATE_STATS=1 SCUI_DEBUG_EVENTS_DIR="$native" "$@" --debug >"$events/out" 2>&1 &
    pid=$!
    # Two lines: the first covers the start. / 兩行：第一行含啟動。
    for (( i = 0; i < limit * 2; i++ )); do
        lines=0; [[ -f "$events/p132-debug-events.log" ]] && lines=$(grep -ac 'P132 BENCH' "$events/p132-debug-events.log"); (( lines >= 2 )) && break
        kill -0 "$pid" 2>/dev/null || break
        perl -e "select(undef, undef, undef, 0.5)"
    done
    # What the compositor spends on it, which no process sees of itself; Windows only. typeperf writes CSV:
    # header, then one row a second. / 合成器為它花的 CPU,行程自己看不到；只有 Windows。typeperf 輸出 CSV:標頭之後每秒一列。
    dwm=""
    if command -v typeperf.exe >/dev/null 2>&1; then
        MSYS2_ARG_CONV_EXCL='*' typeperf.exe -sc 3 '\Process(dwm)\% Processor Time' 2>/dev/null | tr -d '\r' | grep '^"' > "$events/dwm.csv"
        dwm="$(csv2 -r --json -i "$events/dwm.csv" 2>/dev/null | grep -oE '"[0-9]+\.[0-9]+"' | tr -d '"' | awk '{s+=$1;n++} END{if(n) printf "%.1f", s/n}')"
    fi
    alive=1; kill -0 "$pid" 2>/dev/null || alive=0
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
    line="$(grep -a 'P132 BENCH' "$events/p132-debug-events.log" 2>/dev/null | tail -1 | sed -E 's/^.*(P132 BENCH)/\1/' | tr -d '\r')"
    stats="$(grep -a 'update-stats:' "$events/out" 2>/dev/null | tail -1 | sed -E 's/.*update-stats: //' | tr -d '\r')"
    if [[ -z "$line" ]]; then
        line="P132 BENCH $setting n/a (nothing logged in ${limit}s; still running: $alive)"
        (( missing++ ))
    fi
    printf '%s%s%s\n' "$line" "${dwm:+ dwmcpu%=$dwm}" "${stats:+ | $stats}" | tee -a "$log"
done
rm -f "$events/p132-debug-events.log" "$events/out" "$events/dwm.csv"; rmdir "$events" 2>/dev/null
printf '%s settings, %s without a number\n' "${#settings}" "$missing" | tee -a "$log"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    { printf '### P132 bench (a log, not a verdict)\n\n```\n'; cat "$log"; printf '```\n'; } >> "$GITHUB_STEP_SUMMARY"
fi
exit 0
