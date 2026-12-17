#!/usr/bin/env zsh
# Launches P134, a native view through a representable (on Android an androidx Fragment).
#   zsh testapp/test.zsh P134                 show the app; the verdict is in its window
#   zsh testapp/test.zsh P134 --actionfile    wait, then expect P134 PASS
#
# 啟動 P134:經由 representable 承載的原生 view(Android 上是 androidx Fragment)。
#   zsh testapp/test.zsh P134                 顯示 app,結果在視窗裡
#   zsh testapp/test.zsh P134 --actionfile    等待，預期 P134 PASS
set -euo pipefail
script_path="${0:A}"
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 0
fi
support_dir="${0:a:h}"
export TEST_APP="P134"
export TEST_TITLE="P134 Fragment representable"
export TEST_LOG_NAME="p134-debug-events.log"
export TEST_MARKER=""
export TEST_SUMMARY_PATTERN="P134"
export TEST_TARGET="both"
exec zsh "$support_dir/test_common.zsh" "$@"
