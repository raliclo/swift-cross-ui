#!/usr/bin/env zsh
# Logs what blending over the window costs: P132 once per setting, its own ticks/s, CPU and
# memory read from its debug log. A log, not a verdict: the runner has no GPU and its numbers
# compare only with the same job's earlier runs. Always exits 0; a setting that logged nothing says so.
#   zsh testapp/test_support/ci_p132_bench.zsh LOG SECONDS COMMAND [ARGS...]
#   zsh testapp/test_support/ci_p132_bench.zsh --help
# 記錄在視窗之上混合的成本:P132 每個設定跑一次，從它自己的 debug log 讀取每秒更新次數、CPU 與記憶體。只是紀錄，不是判定:
# runner 沒有 GPU,數字只能和同一個工作先前的執行比較。一律以 0 結束；沒有記到數字的設定會寫明。
set -uo pipefail
script_path="${0:A}"
if [[ "${1:-}" == --help || $# -lt 3 ]]; then sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'; exit 0; fi
log="$1" seconds=$2
shift 2
events="${TMPDIR:-/tmp}/p132-bench.$$"
mkdir -p "$events" "${log:h}"
: > "$log"
typeset -a settings
settings=(
    plain:4:anim:420x760 multiply:4:anim:420x760 hole:4:anim:420x760 small:4:anim:420x760
    plain:100:anim:420x760 hole:100:anim:420x760 plain:100:anim:420x760:list hole:100:anim:420x760:list
    plain:2:busy:420x760 hole:2:busy:420x760
)
missing=0
for setting in "${settings[@]}"; do
    rm -f "$events/p132-debug-events.log"
    native="$events"; command -v cygpath >/dev/null 2>&1 && native="$(cygpath -m "$events")"
    P132_BENCH="$setting" SCUI_DEBUG_EVENTS_DIR="$native" "$@" --debug >/dev/null 2>&1 &
    pid=$!
    perl -e "select(undef, undef, undef, $seconds)"
    alive=1; kill -0 "$pid" 2>/dev/null || alive=0
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
    # The last line: the app has settled by then. / 最後一行：此時 app 已穩定。
    line="$(grep -a 'P132 BENCH' "$events/p132-debug-events.log" 2>/dev/null | tail -1 | sed -E 's/^.*(P132 BENCH)/\1/' | tr -d '\r')"
    if [[ -z "$line" ]]; then
        line="P132 BENCH $setting n/a (nothing logged in ${seconds}s; still running: $alive)"
        (( missing++ ))
    fi
    printf '%s\n' "$line" | tee -a "$log"
done
rm -f "$events/p132-debug-events.log"; rmdir "$events" 2>/dev/null
printf '%s settings, %s without a number\n' "${#settings}" "$missing" | tee -a "$log"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    { printf '### P132 bench (a log, not a verdict)\n\n```\n'; cat "$log"; printf '```\n'; } >> "$GITHUB_STEP_SUMMARY"
fi
